import BackgroundTasks
import Foundation
import UIKit
import UserNotifications
#if canImport(WidgetKit)
import WidgetKit
#endif

@MainActor
final class AcademicChangeNotificationService: NSObject {
    static let shared = AcademicChangeNotificationService()

    static let enabledDefaultsKey = "academic_change_notifications_enabled"
    static let lastCheckDefaultsKey = "academic_change_notifications_last_check"

    private static let snapshotDefaultsKey = "academic_change_notifications_snapshot_v1"
    private static let failureCountDefaultsKey = "academic_change_notifications_failure_count"
    private static let lastAttemptDefaultsKey = "academic_change_notifications_last_attempt"
    private static let taskIdentifier = "com.OrDinaD.MyIIS.academic-refresh"
    private static let minimumRefreshDelay: TimeInterval = 30 * 60
    private static let foregroundRefreshInterval: TimeInterval = 5 * 60
    private static let maximumRetryDelay: TimeInterval = 4 * 60 * 60
    private static let maxNotificationItems = 4

    private let apiService: APIService
    private let dormitoryService: DormitoryService
    private let credentialStore = CredentialStore.shared
    private let userDefaults = UserDefaults.standard
    private let notificationCenter = UNUserNotificationCenter.current()
    private let logService = LogService.shared

    private var didRegisterBackgroundTask = false
    private var activeCheckTask: Task<Void, Never>?
    private var isChecking = false

    private override init() {
        let api = APIService()
        self.apiService = api
        self.dormitoryService = DormitoryService(apiService: api)
        super.init()
    }

    var isEnabled: Bool {
        userDefaults.bool(forKey: Self.enabledDefaultsKey)
    }

    func configureAtLaunch() {
        notificationCenter.delegate = self
        registerBackgroundRefreshTask()

        if isEnabled {
            scheduleBackgroundRefresh()
        }
    }

    @discardableResult
    func enableFromUserAction() async -> Bool {
        guard await requestNotificationAuthorizationIfNeeded() else {
            setEnabled(false)
            return false
        }

        setEnabled(true)
        await checkForChanges(deliverNotifications: false, reason: "initial-baseline")
        scheduleBackgroundRefresh()
        return true
    }

    func disableFromUserAction() {
        setEnabled(false)
        activeCheckTask?.cancel()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskIdentifier)
    }

    func checkWhenAppBecomesActive() {
        guard isEnabled else { return }
        guard activeCheckTask == nil else {
            logService.log("ℹ️ Academic refresh skipped: another check is already running.")
            return
        }
        if let lastCheck = userDefaults.object(forKey: Self.lastCheckDefaultsKey) as? Date,
           Date().timeIntervalSince(lastCheck) < Self.foregroundRefreshInterval {
            logService.log("ℹ️ Academic refresh skipped: foreground data is still fresh.")
            return
        }

        activeCheckTask = Task { [weak self] in
            guard let self else { return }
            await self.checkForChanges(deliverNotifications: true, reason: "foreground")
            self.activeCheckTask = nil
        }
    }

    func scheduleBackgroundRefresh() {
        guard isEnabled else { return }

        let delay = nextBackgroundRefreshDelay
        let earliestDate = Date(timeIntervalSinceNow: delay)
        let request = BGAppRefreshTaskRequest(identifier: Self.taskIdentifier)
        request.earliestBeginDate = earliestDate

        do {
            try BGTaskScheduler.shared.submit(request)
            logService.log(
                "✅ Academic background refresh scheduled no earlier than \(Self.logDateFormatter.string(from: earliestDate))."
            )
        } catch {
            logService.log("⚠️ Failed to schedule academic refresh: \(error.localizedDescription)")
        }
    }

    @discardableResult
    private func checkForChanges(deliverNotifications: Bool, reason: String) async -> Bool {
        guard isEnabled, !isChecking else { return false }
        isChecking = true
        defer { isChecking = false }

        async let attendance: Void = checkAttendance(deliverNotifications: deliverNotifications)
        let success = await checkAcademicSources(deliverNotifications: deliverNotifications, reason: reason)
        await attendance
        return success
    }

    private func checkAcademicSources(deliverNotifications: Bool, reason: String) async -> Bool {
        let startedAt = Date()
        userDefaults.set(startedAt, forKey: Self.lastAttemptDefaultsKey)
        logService.log("🔄 Academic refresh started (\(reason)).")

        do {
            let changes = try await fetchChanges(deliverNotifications: deliverNotifications)
            let duration = Date().timeIntervalSince(startedAt)
            logService.log(
                "✅ Academic refresh completed (\(reason)) in \(String(format: "%.2f", duration)) s; changes: \(changes.count)."
            )
            return true
        } catch is CancellationError {
            let duration = Date().timeIntervalSince(startedAt)
            logService.log(
                "ℹ️ Academic refresh cancelled (\(reason)) after \(String(format: "%.2f", duration)) s."
            )
            return false
        } catch {
            let duration = Date().timeIntervalSince(startedAt)
            logService.log(
                "⚠️ Academic refresh failed (\(reason)) after \(String(format: "%.2f", duration)) s: \(error.localizedDescription)"
            )
            return false
        }
    }

    private func checkAttendance(deliverNotifications: Bool) async {
        guard let userID = AuthenticationService.shared.currentUser?.id, userID > 0, !APIService.isDemoMode else { return }

        async let omissions = try? apiService.getDisrespectfulOmissions(allowsOfflineFallback: false)
        async let certificates = fetchAttendanceCertificateIDs()
        let (newOmissions, newCertificates) = await (omissions, certificates)
        guard !Task.isCancelled, isEnabled, AuthenticationService.shared.currentUser?.id == userID,
              newOmissions != nil || newCertificates != nil else { return }

        let key = "academic_attendance_snapshot_v1.\(userID)"
        var snapshot = UserDefaultsPayloadStore.load(forKey: key, from: userDefaults)
            .flatMap { try? JSONDecoder().decode(AttendanceNotificationSnapshot.self, from: $0) }
            ?? AttendanceNotificationSnapshot()
        let changes = snapshot.update(
            omissions: newOmissions,
            certificateIDs: newCertificates
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaultsPayloadStore.save(data, forKey: key, in: userDefaults)
        }
        guard deliverNotifications else { return }

        for source in [AcademicChangeSource.omission, .attendanceCertificate] {
            let items = changes.filter { $0.source == source }
            if !items.isEmpty {
                await deliverNotification(for: items, attendanceUserID: userID)
            }
        }
    }

    private func fetchAttendanceCertificateIDs() async -> Set<Int>? {
        do {
            let response = try await apiService.getOmissionsByStudent(allowsOfflineFallback: false)
            return Set(response.omissionDtoList.map(\.id))
        } catch APIError.serverError(let statusCode, _) where statusCode == 404 {
            // The Attendance screen treats this response as an empty certificate list.
            return []
        } catch {
            return nil
        }
    }

    private func fetchChanges(deliverNotifications: Bool) async throws -> [AcademicChangeItem] {
        let personalProfile = try await ensureAuthenticatedIfPossible()

        async let markbookResponse = apiService.getMarkbook()
        async let ratingLessonsResponse = apiService.getPersonalRating().lessons
        async let dormitoryApplicationsResponse = fetchDormitoryApplicationsForMonitoring()
        async let penaltiesResponse = fetchPenaltiesForMonitoring()
        async let certificatesResponse = fetchCertificatesForMonitoring()
        async let studyPlanResponse = fetchStudyPlanForMonitoring(group: personalProfile.studentGroup)
        let (markbook, lessons, dormitoryApplications, penalties, certificates, studyPlan) = try await (
            markbookResponse,
            ratingLessonsResponse,
            dormitoryApplicationsResponse,
            penaltiesResponse,
            certificatesResponse,
            studyPlanResponse
        )

        let now = Date()
        let oldSnapshot = loadSnapshot()
        let newSnapshot = AcademicChangeSnapshot(
            markbook: markbook,
            ratingLessons: lessons,
            dormitoryApplications: dormitoryApplications,
            penalties: penalties,
            certificates: certificates,
            studyPlan: studyPlan,
            previousSnapshot: oldSnapshot
        )
        GradebookCacheStore.save(markbook: markbook, currentCourse: personalProfile.course, updatedAt: now)
        if let oldSnapshot {
            for applicationID in newSnapshot.newlySettledDormitoryApplicationIDs(since: oldSnapshot) {
                DormitorySettlementRevealStore.markPending(
                    applicationID: applicationID,
                    for: AuthenticationService.shared.currentUser?.id,
                    userDefaults: userDefaults
                )
            }
        }
        saveSnapshot(newSnapshot)
        updateWidgetSnapshot(with: newSnapshot)
        userDefaults.set(now, forKey: Self.lastCheckDefaultsKey)

        guard deliverNotifications, let oldSnapshot else { return [] }
        let changes = newSnapshot.changes(since: oldSnapshot).filter {
            $0.source != .schedule || ScheduleNotificationMonitorService.shared.isScheduleChangesEnabled
        }
        if !changes.isEmpty {
            await deliverNotification(for: changes)
        }
        return changes
    }

}

private extension AcademicChangeNotificationService {
    func registerBackgroundRefreshTask() {
        guard !didRegisterBackgroundTask else { return }

        didRegisterBackgroundTask = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskIdentifier, using: .main) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor [weak self] in
                guard let self else {
                    refreshTask.setTaskCompleted(success: false)
                    return
                }
                self.handleAppRefresh(refreshTask)
            }
        }

        if !didRegisterBackgroundTask {
            logService.log("⚠️ Failed to register academic background refresh task.")
        }
    }

    private func handleAppRefresh(_ task: BGAppRefreshTask) {
        logService.log("🌙 Academic background refresh was launched by iOS.")
        scheduleBackgroundRefresh()

        var isCompleted = false
        func completeOnce(success: Bool) {
            guard !isCompleted else { return }
            isCompleted = true
            task.setTaskCompleted(success: success)
        }

        let refreshTask = Task { [weak self] in
            guard let self else {
                completeOnce(success: false)
                return
            }

            let success = await self.checkForChanges(deliverNotifications: true, reason: "background")
            guard !Task.isCancelled else { return }
            self.recordBackgroundResult(success: success)
            self.scheduleBackgroundRefresh()
            completeOnce(success: success)
        }

        task.expirationHandler = { [weak self] in
            refreshTask.cancel()
            Task { @MainActor [weak self] in
                self?.logService.log("⏳ Academic background refresh expired; cancelling requests.")
                completeOnce(success: false)
            }
        }
    }

    private var nextBackgroundRefreshDelay: TimeInterval {
        let failureCount = max(0, userDefaults.integer(forKey: Self.failureCountDefaultsKey))
        guard failureCount > 0 else { return Self.minimumRefreshDelay }

        let multiplier = pow(2.0, Double(min(failureCount, 3)))
        return min(Self.minimumRefreshDelay * multiplier, Self.maximumRetryDelay)
    }

    private func recordBackgroundResult(success: Bool) {
        if success {
            userDefaults.set(0, forKey: Self.failureCountDefaultsKey)
        } else {
            let currentCount = userDefaults.integer(forKey: Self.failureCountDefaultsKey)
            userDefaults.set(min(currentCount + 1, 3), forKey: Self.failureCountDefaultsKey)
        }
    }

    private func requestNotificationAuthorizationIfNeeded() async -> Bool {
        let settings = await notificationCenter.notificationSettings()

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            do {
                return try await notificationCenter.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                logService.log("⚠️ Notification authorization failed: \(error.localizedDescription)")
                return false
            }
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    private func deliverNotification(for changes: [AcademicChangeItem], attendanceUserID: Int? = nil) async {
        let settings = await notificationCenter.notificationSettings()
        guard !Task.isCancelled, isEnabled,
              settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        if let attendanceUserID, AuthenticationService.shared.currentUser?.id != attendanceUserID { return }

        let shownChanges = Array(changes.prefix(Self.maxNotificationItems))
        let isSettlementUpdate = changes.contains(where: isDormitorySettlementUpdate)
        let content = UNMutableNotificationContent()
        content.title = isSettlementUpdate
            ? NSLocalizedString("dormitory_notification_status_title", comment: "")
            : notificationTitle(for: changes)
        content.body = isSettlementUpdate
            ? NSLocalizedString("dormitory_notification_status_body", comment: "")
            : notificationBody(for: shownChanges, totalCount: changes.count)
        content.sound = .default
        content.threadIdentifier = isSettlementUpdate ? "dormitory-status" : "academic-updates"
        content.categoryIdentifier = isSettlementUpdate ? "dormitory-status" : "academic-updates"
        if isSettlementUpdate {
            content.userInfo = ["destination": AppSection.dormitory.rawValue]
        } else if let attendanceUserID {
            content.threadIdentifier = "attendance-updates"
            content.userInfo = ["destination": AppSection.attendance.rawValue, "accountID": attendanceUserID]
        }

        let request = UNNotificationRequest(
            identifier: "academic-updates-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )

        do {
            try await notificationCenter.add(request)
        } catch {
            logService.log("⚠️ Failed to deliver academic notification: \(error.localizedDescription)")
        }
    }

    private func isDormitorySettlementUpdate(_ change: AcademicChangeItem) -> Bool {
        change.source == .dormitory &&
            change.signature.contains("|status|") &&
            change.value.localizedCaseInsensitiveContains(DormitoryApplicationStatus.settled.rawValue)
    }

    private func notificationTitle(for changes: [AcademicChangeItem]) -> String {
        let hasMarkbook = changes.contains { $0.source == .markbook }
        let hasRating = changes.contains { $0.source == .rating }
        let hasOmissions = changes.contains { $0.source == .omission }
        let hasDormitory = changes.contains { $0.source == .dormitory }
        let hasPenalty = changes.contains { $0.source == .penalty }
        let hasCertificate = changes.contains { $0.source == .certificate }
        let hasSchedule = changes.contains { $0.source == .schedule }

        if changes.contains(where: { $0.source == .attendanceCertificate }) {
            return NSLocalizedString("attendance_notification_certificate_title", comment: "")
        }

        if hasSchedule {
            return "Обновление расписания"
        }

        if hasCertificate && !hasMarkbook && !hasRating && !hasOmissions && !hasDormitory && !hasPenalty {
            return "Обновление справок"
        }

        if hasPenalty && !hasMarkbook && !hasRating && !hasOmissions && !hasDormitory && !hasCertificate {
            return "Взыскания и поощрения"
        }

        if hasDormitory && !hasMarkbook && !hasRating && !hasOmissions && !hasPenalty && !hasCertificate {
            return "Общежитие обновлено"
        }

        if hasOmissions && !hasMarkbook && !hasRating && !hasDormitory && !hasPenalty && !hasCertificate {
            return NSLocalizedString("attendance_notification_hours_title", comment: "")
        }

        if hasDormitory || hasOmissions || hasPenalty || hasCertificate {
            return "Личный кабинет обновлён"
        }

        switch (hasMarkbook, hasRating) {
        case (true, true):
            return "Новые отметки"
        case (true, false):
            return "Зачётка обновлена"
        case (false, true):
            return "Рейтинг обновлён"
        case (false, false):
            return "Личный кабинет обновлён"
        }
    }

    private func notificationBody(for changes: [AcademicChangeItem], totalCount: Int) -> String {
        let lines = changes.map { item in
            item.source == .attendanceCertificate ? item.value : "\(item.subject): \(item.value)"
        }

        if totalCount > changes.count {
            return (lines + ["И ещё: \(totalCount - changes.count)"]).joined(separator: "\n")
        }

        return lines.joined(separator: "\n")
    }

    private func ensureAuthenticatedIfPossible() async throws -> PersonalProfile {
        if let user = await MainActor.run(body: { AuthenticationService.shared.currentUser }) {
            return PersonalProfile(
                firstName: user.firstName,
                lastName: user.lastName,
                middleName: user.middleName,
                belarusianFirstName: user.belarusianFirstName,
                belarusianLastName: user.belarusianLastName,
                belarusianMiddleName: user.belarusianMiddleName,
                birthDate: user.birthDay,
                photoUrl: user.photo,
                course: user.education.course,
                faculty: user.education.faculty,
                speciality: user.education.speciality,
                studentGroup: user.education.group,
                rating: user.rating
            )
        }

        do {
            return try await apiService.getPersonalProfile()
        } catch APIError.unauthorized {
            guard let credentials = try credentialStore.retrieve() else {
                throw APIError.unauthorized(message: "Не удалось восстановить сессию")
            }

            _ = try await apiService.login(username: credentials.username, password: credentials.password)
            return try await apiService.getPersonalProfile()
        }
    }

    private func fetchDormitoryApplicationsForMonitoring() async -> [DormitoryQueueApplication]? {
        do {
            return try await dormitoryService.fetchApplications()
        } catch is CancellationError {
            return nil
        } catch {
            logService.log("⚠️ Dormitory change check failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func fetchPenaltiesForMonitoring() async -> [ServiceJSONObject]? {
        do {
            let api = ServiceEndpointsAPI()
            return try await api.fetchPenalties()
        } catch is CancellationError {
            return nil
        } catch {
            logService.log("⚠️ Penalties change check failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func fetchCertificatesForMonitoring() async -> [CertificateRequest]? {
        do {
            let service = StudyService()
            return try await service.fetchDashboard().certificates
        } catch is CancellationError {
            return nil
        } catch {
            logService.log("⚠️ Certificates change check failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func fetchStudyPlanForMonitoring(group: String?) async -> StudyPlan? {
        guard let group = group, !group.isEmpty else { return nil }
        do {
            return try await apiService.getStudyPlan(for: group)
        } catch is CancellationError {
            return nil
        } catch {
            logService.log("⚠️ Study plan change check failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func updateWidgetSnapshot(with snapshot: AcademicChangeSnapshot) {
        let totalHours = snapshot.omissionItems.reduce(0) { $0 + $1.hours }
        let previousHours = MyIISDataStore.loadData()?.unexcusedAbsences

        MyIISDataStore.update(unexcusedAbsences: totalHours)
        AttendanceWidgetDataStore.save(
            AttendanceWidgetSnapshot(
                monthTitle: "семестр",
                unexcusedHours: totalHours,
                updatedAt: Date()
            )
        )

#if canImport(WidgetKit)
        if previousHours != totalHours {
            WidgetCenter.shared.reloadTimelines(ofKind: AttendanceWidgetConstants.kind)
        }
#endif
    }

    private static let logDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.dateStyle = .short
        formatter.timeStyle = .medium
        return formatter
    }()

    private func setEnabled(_ enabled: Bool) {
        userDefaults.set(enabled, forKey: Self.enabledDefaultsKey)
        if !enabled {
            userDefaults.set(0, forKey: Self.failureCountDefaultsKey)
        }
    }

    private func loadSnapshot() -> AcademicChangeSnapshot? {
        guard let data = UserDefaultsPayloadStore.load(forKey: Self.snapshotDefaultsKey, from: userDefaults) else {
            return nil
        }

        return try? JSONDecoder().decode(AcademicChangeSnapshot.self, from: data)
    }

    private func saveSnapshot(_ snapshot: AcademicChangeSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        _ = UserDefaultsPayloadStore.save(data, forKey: Self.snapshotDefaultsKey, in: userDefaults)
    }
}

extension AcademicChangeNotificationService: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let request = notification.request
        let isScheduleAlert = request.identifier.hasPrefix("schedule-change-")
            || (request.content.userInfo["action"] as? String) == "schedule_update"
        if isScheduleAlert || request.identifier.hasPrefix("exam-reminder-") {
            guard let group = request.content.userInfo["group"] as? String,
                  group == AuthenticationService.shared.currentUser?.education.group.nilIfBlank else { return [] }
        }
        if isScheduleAlert, !ScheduleNotificationMonitorService.shared.isScheduleChangesEnabled {
            return []
        }
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let payload = response.notification.request.content.userInfo
        let section = (payload["destination"] as? String).flatMap(AppSection.init(rawValue:))
            ?? ((payload["action"] as? String) == "schedule_update" ? .schedule : nil)
        guard let section else { return }

        let accountID = payload["accountID"] as? Int
        await MainActor.run {
            if let accountID, AuthenticationService.shared.currentUser?.id != accountID {
                return
            }
            if section == .attendance {
                AppRouter.shared.navigate(toNotification: .attendance)
            } else {
                AppRouter.shared.navigate(to: section)
            }
        }
    }
}

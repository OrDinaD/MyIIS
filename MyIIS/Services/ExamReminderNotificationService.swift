import Foundation
import UserNotifications

@MainActor
final class ExamReminderNotificationService {
    static let shared = ExamReminderNotificationService()

    private let notificationCenter: UNUserNotificationCenter
    private let calendar: Calendar
    private var pendingUpdate: Task<Int, Never>?
    private static let prefix = "exam-reminder-"

    private var accountKey: String? {
        guard let user = AuthenticationService.shared.currentUser,
              let group = user.education.group.nilIfBlank else { return nil }
        return "examReminders.v3.\(user.id).\(group)"
    }

    var isEnabled: Bool {
        guard let accountKey else { return false }
        return UserDefaults.standard.bool(forKey: accountKey)
    }

    func setEnabled(_ enabled: Bool) async {
        guard let accountKey, let group = AuthenticationService.shared.currentUser?.education.group.nilIfBlank else { return }
        if enabled {
            guard await requestAuthorizationIfNeeded(), accountKey == self.accountKey else { return }
        }
        UserDefaults.standard.set(enabled, forKey: accountKey)
        if enabled {
            await ScheduleNotificationMonitorService.shared.checkForUpdates(forcedGroup: group, suppressLocalAlerts: true)
        } else {
            pendingUpdate?.cancel()
            await removeObsoleteReminders()
        }
    }

    private init(
        notificationCenter: UNUserNotificationCenter = .current(),
        calendar: Calendar = .current
    ) {
        self.notificationCenter = notificationCenter
        self.calendar = calendar
    }

    @discardableResult
    func scheduleIfAuthorized(exams: [DisciplineSchedule], groupName: String) async -> Int {
        guard isEnabled else { return 0 }
        let settings = await notificationCenter.notificationSettings()
        guard Self.isAuthorized(settings.authorizationStatus) else { return 0 }
        return await enqueue(exams: exams, groupName: groupName)
    }

    @discardableResult
    func scheduleFromUserAction(exams: [DisciplineSchedule], groupName: String) async -> Int {
        guard let accountKey, await requestAuthorizationIfNeeded(), accountKey == self.accountKey,
              AuthenticationService.shared.currentUser?.education.group.nilIfBlank == groupName else { return 0 }
        UserDefaults.standard.set(true, forKey: accountKey)
        return await enqueue(exams: exams, groupName: groupName)
    }

    func removeObsoleteReminders() async {
        _ = await pendingUpdate?.value
        let requests = await notificationCenter.pendingNotificationRequests()
        let current = AuthenticationService.shared.currentUser?.education.group.nilIfBlank
        let keep = isEnabled ? current.map(identifierPrefix) : nil
        let obsolete = requests.map(\.identifier).filter { identifier in
            guard identifier.hasPrefix(Self.prefix) else { return false }
            return keep.map { !identifier.hasPrefix($0) } ?? true
        }
        notificationCenter.removePendingNotificationRequests(withIdentifiers: obsolete)
    }

    private func enqueue(exams: [DisciplineSchedule], groupName: String) async -> Int {
        guard isEnabled, AuthenticationService.shared.currentUser?.education.group.nilIfBlank == groupName else { return 0 }
        let previous = pendingUpdate
        previous?.cancel()
        let update = Task {
            _ = await previous?.value
            guard !Task.isCancelled else { return 0 }
            return await schedule(exams: exams, groupName: groupName)
        }
        pendingUpdate = update
        return await update.value
    }

    private func schedule(exams: [DisciplineSchedule], groupName: String) async -> Int {
        let prefix = identifierPrefix(for: groupName)
        let pending = await notificationCenter.pendingNotificationRequests()
        guard !Task.isCancelled, isEnabled, prefix == identifierPrefix(for: groupName),
              AuthenticationService.shared.currentUser?.education.group.nilIfBlank == groupName else { return 0 }
        let oldIDs = pending.map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        notificationCenter.removePendingNotificationRequests(withIdentifiers: oldIDs)

        let selection = ExamSelection(group: groupName)
        let byDate = Self.dailyReminders(exams.filter(selection.includes), group: groupName, calendar: calendar, now: Date())
        var scheduledCount = 0
        for date in byDate.keys.sorted() {
            guard !Task.isCancelled, isEnabled, prefix == identifierPrefix(for: groupName),
                  let items = byDate[date] else { break }
            let identifier = "\(prefix)\(Int(date.timeIntervalSince1970))"
            let content = UNMutableNotificationContent()
            content.title = "Завтра экзамен · \(groupName)"
            content.userInfo = ["group": groupName, "destination": AppSection.schedule.rawValue]
            content.body = items
            content.sound = .default
            content.threadIdentifier = "exam-reminders"
            content.categoryIdentifier = "exam-reminders"

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(
                identifier: identifier,
                content: content,
                trigger: trigger
            )

            do {
                try await notificationCenter.add(request)
                scheduledCount += 1
            } catch {
                LogService.shared.log("⚠️ Failed to schedule exam reminder: \(error.localizedDescription)")
            }
        }

        return scheduledCount
    }

    static func dailyReminders(
        _ exams: [DisciplineSchedule], group: String, calendar: Calendar, now: Date
    ) -> [Date: String] {
        var days: [Date: [DisciplineSchedule]] = [:]
        for exam in exams where exam.isExamReminderEligible(for: group) {
            guard let examDate = exam.lessonDate,
                  let previous = calendar.date(byAdding: .day, value: -1, to: examDate),
                  let date = calendar.date(bySettingHour: 19, minute: 30, second: 0, of: previous),
                  date > now else { continue }
            days[date, default: []].append(exam)
        }
        return days.mapValues { notificationBody(for: $0) }
    }

    private static func notificationBody(for exams: [DisciplineSchedule]) -> String {
        let lines = exams.map { exam in
            [exam.title, exam.timeRange, exam.location].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return Set(lines).sorted().joined(separator: "\n")
    }

    private func requestAuthorizationIfNeeded() async -> Bool {
        let settings = await notificationCenter.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            do {
                return try await notificationCenter.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                LogService.shared.log("⚠️ Exam reminder authorization failed: \(error.localizedDescription)")
                return false
            }
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func accepts(_ identifier: String, group: String) -> Bool {
        isEnabled && identifier.hasPrefix(identifierPrefix(for: group))
    }

    private func identifierPrefix(for groupName: String) -> String {
        "\(Self.prefix)v3-\(groupName)-\(AuthenticationService.shared.currentUser?.id ?? 0)-"
    }

    private static func isAuthorized(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined, .denied:
            return false
        @unknown default:
            return false
        }
    }
}

@MainActor
private struct ExamSelection {
    let subgroup: Int
    let teachers: [String: Int]
    let languageTeacher: Int?

    init(group: String) {
        let defaults = UserDefaults(suiteName: AppGroup.identifier) ?? .standard
        let suffix = "." + group
        subgroup = defaults.integer(forKey: ScheduleServiceViewModel.subgroupFilterByGroupDefaultsKey + suffix)
        teachers = defaults.dictionary(forKey: ScheduleServiceViewModel.subjectSubgroupDefaultsKey + suffix) as? [String: Int] ?? [:]
        languageTeacher = defaults.object(forKey: ScheduleServiceViewModel.languageSubgroupDefaultsKey + suffix) as? Int
    }

    func includes(_ exam: DisciplineSchedule) -> Bool {
        if exam.subgroup != 0, exam.subgroup != subgroup { return false }
        let key = ScheduleServiceViewModel.subjectKey(exam)
        let teacher = ScheduleServiceViewModel.isLanguageSubject(key) ? languageTeacher : teachers[key]
        guard let teacher else { return true }
        return exam.employees.contains { $0.id == teacher }
    }
}

extension DisciplineSchedule {
    func isExamReminderEligible(for group: String) -> Bool {
        let type = lessonTypeAbbrev.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groups = studentGroups.compactMap { $0.name?.nilIfBlank }
        return !isAnnouncement && ["экзамен", "экз", "экз."].contains(type)
            && groups.contains(group) && !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

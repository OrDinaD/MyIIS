import Foundation
import UserNotifications

@MainActor
final class ExamReminderNotificationService {
    static let shared = ExamReminderNotificationService()

    private let notificationCenter: UNUserNotificationCenter
    private let calendar: Calendar
    private var pendingUpdate: Task<Int, Never>?
    private static let prefix = "exam-reminder-"

    private init(
        notificationCenter: UNUserNotificationCenter = .current(),
        calendar: Calendar = .current
    ) {
        self.notificationCenter = notificationCenter
        self.calendar = calendar
    }

    @discardableResult
    func scheduleIfAuthorized(exams: [DisciplineSchedule], groupName: String) async -> Int {
        let settings = await notificationCenter.notificationSettings()
        guard Self.isAuthorized(settings.authorizationStatus) else { return 0 }
        return await enqueue(exams: exams, groupName: groupName)
    }

    @discardableResult
    func scheduleFromUserAction(exams: [DisciplineSchedule], groupName: String) async -> Int {
        guard await requestAuthorizationIfNeeded() else { return 0 }
        return await enqueue(exams: exams, groupName: groupName)
    }

    func removeObsoleteReminders() async {
        _ = await pendingUpdate?.value
        let requests = await notificationCenter.pendingNotificationRequests()
        let current = AuthenticationService.shared.currentUser?.education.group.nilIfBlank
        let keep = current.map(identifierPrefix)
        let obsolete = requests.map(\.identifier).filter { identifier in
            guard identifier.hasPrefix(Self.prefix) else { return false }
            return keep.map { !identifier.hasPrefix($0) } ?? true
        }
        notificationCenter.removePendingNotificationRequests(withIdentifiers: obsolete)
    }

    private func enqueue(exams: [DisciplineSchedule], groupName: String) async -> Int {
        guard AuthenticationService.shared.currentUser?.education.group.nilIfBlank == groupName else { return 0 }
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
        guard !Task.isCancelled, AuthenticationService.shared.currentUser?.education.group.nilIfBlank == groupName else { return 0 }
        let oldIDs = pending.map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        notificationCenter.removePendingNotificationRequests(withIdentifiers: oldIDs)

        let selection = ExamSelection(group: groupName)
        let examItems = exams
            .filter(selection.includes)
            .filter { $0.isExamReminderEligible(for: groupName) }
            .compactMap { exam -> (exam: DisciplineSchedule, reminderDate: Date)? in
                guard let reminderDate = reminderDate(for: exam) else { return nil }
                return (exam, reminderDate)
            }
            .sorted { lhs, rhs in lhs.reminderDate < rhs.reminderDate }

        var scheduledCount = 0
        var seen = Set<String>()
        for item in examItems {
            guard !Task.isCancelled, AuthenticationService.shared.currentUser?.education.group.nilIfBlank == groupName else { break }
            let identifier = "\(prefix)\(Int(item.reminderDate.timeIntervalSince1970))-\(item.exam.startLessonTime)-\(item.exam.title)"
            guard seen.insert(identifier).inserted else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Завтра экзамен · \(groupName)"
            content.userInfo = ["group": groupName, "destination": AppSection.schedule.rawValue]
            content.body = notificationBody(for: item.exam)
            content.sound = .default
            content.threadIdentifier = "exam-reminders"
            content.categoryIdentifier = "exam-reminders"

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.reminderDate)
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

    private func reminderDate(for exam: DisciplineSchedule) -> Date? {
        guard let examDate = exam.lessonDate else { return nil }
        guard let previousDay = calendar.date(byAdding: .day, value: -1, to: examDate) else { return nil }
        let reminderDate = calendar.date(bySettingHour: 19, minute: 30, second: 0, of: previousDay)
        guard let reminderDate, reminderDate > Date() else { return nil }
        return reminderDate
    }

    private func notificationBody(for exam: DisciplineSchedule) -> String {
        let subject = exam.title.replacingOccurrences(of: "📣 ", with: "")
        var details: [String] = []

        if !exam.timeRange.isEmpty {
            details.append(exam.timeRange)
        }
        if !exam.location.isEmpty {
            details.append(exam.location)
        }

        let suffix = details.isEmpty ? "Проверь время и аудиторию в расписании." : "\(details.joined(separator: ", "))."
        return "Вижу, у тебя завтра \(subject). Выдохни, собери всё нужное и ложись пораньше. \(suffix) Удачи — ты справишься."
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

    private func identifierPrefix(for groupName: String) -> String {
        "\(Self.prefix)v2-\(groupName)-"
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
        if exam.subgroup != 0 { return exam.subgroup == subgroup }
        let key = ScheduleServiceViewModel.subjectKey(exam)
        let teacher = ScheduleServiceViewModel.isLanguageSubject(key) ? languageTeacher : teachers[key]
        guard let teacher, !exam.employees.isEmpty else { return true }
        return exam.employees.contains { $0.id == teacher }
    }
}

private extension DisciplineSchedule {
    func isExamReminderEligible(for group: String) -> Bool {
        let type = lessonTypeAbbrev.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groups = studentGroups.compactMap { $0.name?.nilIfBlank }
        return !isAnnouncement && ["экзамен", "экз", "экз."].contains(type)
            && (groups.isEmpty || groups.contains(group))
    }
}

//
//  ScheduleServiceViewModel+Widgets.swift
//  MyIIS
//

import Foundation

extension ScheduleServiceViewModel {
    private var reminderGroup: String? {
        guard mode == .group, dataSource == .api, let accountGroupName,
              activeGroupNumber == accountGroupName, schedule?.group?.name.nilIfBlank == accountGroupName else { return nil }
        return accountGroupName
    }

    func enableExamRemindersFromUserAction() async {
        guard let groupName = reminderGroup else {
            errorMessage = NSLocalizedString("services_schedule_report_group_missing", comment: "")
            return
        }
        let count = await ExamReminderNotificationService.shared.scheduleFromUserAction(
            exams: schedule?.exams ?? [],
            groupName: groupName
        )
        if count > 0 {
            noticeMessage = String(format: NSLocalizedString("services_schedule_reminders_enabled", comment: ""), count)
        } else {
            noticeMessage = NSLocalizedString("services_schedule_reminders_empty", comment: "")
        }
    }

    func scheduleExamRemindersIfAuthorized() {
        guard let groupName = reminderGroup else { return }
        let exams = schedule?.exams ?? []
        Task {
            await ExamReminderNotificationService.shared.scheduleIfAuthorized(
                exams: exams,
                groupName: groupName
            )
        }
    }

    func updateClassScheduleWidgetSnapshot(from scheduleResponse: PublicScheduleResponse) {
        let resolvedName = scheduleResponse.group?.name.nilIfBlank
            ?? scheduleResponse.employee?.fullName.nilIfBlank
            ?? selectedEmployee?.displayName
            ?? query.nilIfBlank
        guard let groupName = resolvedName, !groupName.isEmpty else { return }
        if !WidgetScheduleSelection.accepts(groupName, in: WidgetScheduleSelection.defaults) {
            return
        }

        let now = Date()
        guard !isLoadingContinuousChunk else { return }
        let events = continuousTimelineDays
            .flatMap { day in
                day.lessons
                    .filter { shouldKeepLessonForWidget($0) }
                    .map { Self.widgetEvent(from: $0, on: day.date) }
            }
            .filter { $0.isUpcoming(at: now) }
            .sorted(by: Self.widgetEventSortingComparator)

        let snapshot = SessionScheduleWidgetSnapshot(
            groupName: groupName,
            startDate: scheduleResponse.startDate,
            endDate: scheduleResponse.endDate,
            events: Array(events.prefix(80)),
            updatedAt: Date()
        )
        ClassScheduleWidgetDataStore.save(snapshot)
        WatchScheduleConnectivityService.shared.activate()
        WatchScheduleConnectivityService.shared.send(snapshot)
    }

    func shouldKeepLessonForWidget(_ lesson: DisciplineSchedule) -> Bool {
        if let subject = subjectSubgroup(for: lesson) {
            return matchesSubjectSubgroup(lesson, subject: subject)
        }
        guard case .subgroup(let value) = subgroupFilter else { return true }
        return lesson.subgroup == 0 || lesson.subgroup == value
    }

    func updateSessionScheduleWidgetSnapshot(from scheduleResponse: PublicScheduleResponse) {
        let resolvedName = scheduleResponse.group?.name.nilIfBlank
            ?? scheduleResponse.employee?.fullName.nilIfBlank
            ?? selectedEmployee?.displayName
            ?? query.nilIfBlank
        guard let groupName = resolvedName, !groupName.isEmpty else { return }
        if !WidgetScheduleSelection.accepts(groupName, in: WidgetScheduleSelection.defaults) {
            return
        }

        let now = Date()
        let events = scheduleResponse.exams
            .filter { shouldKeepLessonForWidget($0) }
            .sorted(by: Self.examSortingComparator)
            .map { Self.widgetEvent(from: $0, on: $0.lessonDate ?? $0.startLessonDate) }
            .filter { $0.isUpcoming(at: now) }

        let snapshot = SessionScheduleWidgetSnapshot(
            groupName: groupName,
            startDate: scheduleResponse.startExamsDate,
            endDate: scheduleResponse.endExamsDate,
            events: events,
            updatedAt: Date()
        )
        SessionScheduleWidgetDataStore.save(snapshot)
    }

    static func widgetEvent(
        from lesson: DisciplineSchedule,
        on date: Date?
    ) -> SessionScheduleWidgetSnapshot.Event {
        let title = lesson.isAnnouncement
            ? lesson.title.replacingOccurrences(of: "📣 ", with: "")
            : (lesson.subject.nilIfBlank ?? lesson.title)
        let subtitle = [lesson.lessonTypeAbbrev.nilIfBlank, lesson.location.nilIfBlank, lesson.note.nilIfBlank]
            .compactMap { $0 }
            .joined(separator: ", ")
            .nilIfBlank
        let primaryEmployee = lesson.employees.first(where: { !$0.fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        let teacherPhotoURL = primaryEmployee.flatMap {
            ScheduleEmployeePhotoURL.make(photoLink: $0.photoLink, employeeID: $0.id)
        }
        return SessionScheduleWidgetSnapshot.Event(
            id: "\(lesson.id)|\(date?.timeIntervalSince1970 ?? 0)",
            date: date,
            startTime: lesson.startLessonTime,
            endTime: lesson.endLessonTime,
            title: title,
            subtitle: subtitle,
            location: lesson.location.nilIfBlank,
            lessonType: lesson.lessonTypeAbbrev.nilIfBlank,
            kind: widgetEventKind(for: lesson),
            subgroup: lesson.subgroup > 0 ? lesson.subgroup : nil,
            teacherName: primaryEmployee?.fullName.nilIfBlank,
            teacherPhotoLink: teacherPhotoURL?.absoluteString
        )
    }

    static func widgetEventSortingComparator(
        lhs: SessionScheduleWidgetSnapshot.Event,
        rhs: SessionScheduleWidgetSnapshot.Event
    ) -> Bool {
        let leftDate = lhs.interval()?.start ?? lhs.date ?? .distantFuture
        let rightDate = rhs.interval()?.start ?? rhs.date ?? .distantFuture
        if leftDate != rightDate {
            return leftDate < rightDate
        }
        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
    }

    static func widgetEventKind(for lesson: DisciplineSchedule) -> SessionScheduleWidgetEventKind {
        if lesson.isAnnouncement { return .announcement }
        let type = lesson.lessonTypeAbbrev.lowercased()
        if type.contains("экзам") { return .exam }
        if type.contains("конс") { return .consultation }
        return .other
    }
}

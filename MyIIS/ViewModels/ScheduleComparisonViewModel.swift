import Foundation
import Observation

struct ScheduleComparisonDay: Identifiable, Sendable {
    let date: Date
    let lessons: [DisciplineSchedule]
    let unavailable: Bool
    var id: Date { date }
}

@MainActor
@Observable
final class ScheduleComparisonViewModel {
    var groupNames: [String]
    var groups: [StudyGroup] = []
    private(set) var isDirectoryLoading = false
    private(set) var directoryError: String?
    var subgroups = [0, 0]
    private(set) var startDate = Calendar.current.startOfDay(for: Date())
    private(set) var activeDates: [Date] = []
    @ObservationIgnored private var calendarDays: [[Date: ScheduleComparisonDay]] = [[:], [:]]

    let dateRange: ClosedRange<Date> = {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (calendar.date(byAdding: .year, value: -1, to: today) ?? today)
            ... (calendar.date(byAdding: .year, value: 1, to: today) ?? today)
    }()

    var previousDay: Date? { activeDates.last { $0 < startDate } }
    var nextDay: Date? { activeDates.first { $0 > startDate } }

    func show(_ date: Date?) {
        guard let date else { return }
        startDate = Calendar.current.startOfDay(for: date)
        days = calendarDays.map { column in column[startDate].map { [$0] } ?? [] }
        rows = ScheduleComparisonBuilder.rows(for: days, groups: groupNames)
    }

    private(set) var schedules: [PublicScheduleResponse?]
    private(set) var errors: [String?] = [nil, nil]
    private(set) var loading = [false, false]
    private(set) var days: [[ScheduleComparisonDay]] = [[], []]
    private(set) var commonWindows: [Date: [String]] = [:]
    private(set) var rows: [ScheduleComparisonRow] = []
    @ObservationIgnored private let api = ServiceEndpointsAPI()
    @ObservationIgnored private var revisions = [UUID(), UUID()]
    @ObservationIgnored private var presentationRevision = UUID()

    init(group: String?, schedule: PublicScheduleResponse?, subgroup: ScheduleSubgroupFilter) {
        groupNames = [group ?? "", ""]
        schedules = [schedule, nil]
        if case .subgroup(let number) = subgroup { subgroups[0] = number }
    }

    func loadDirectory(force: Bool = false) async {
        guard !isDirectoryLoading, groups.isEmpty || force else { return }
        isDirectoryLoading = true
        directoryError = nil
        defer { isDirectoryLoading = false }
        do {
            let result = try await api.fetchAllStudentGroups(preferCachedResponse: !force)
            guard !Task.isCancelled else { return }
            groups = result.sorted { $0.name < $1.name }
        } catch {
            guard !Task.isCancelled else { return }
            directoryError = error.localizedDescription
        }
    }

    func subgroupOptions(_ side: Int) -> [Int] {
        let values = schedules[side]?.orderedDays.flatMap(\.lessons).map(\.subgroup) ?? []
        let exams = schedules[side]?.exams.map(\.subgroup) ?? []
        return [0] + Set((values + exams).filter { $0 > 0 }).sorted()
    }

    func select(_ group: String, side: Int, subgroup: ScheduleSubgroupFilter = .all) async {
        let name = group.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let number: Int
        if case .subgroup(let value) = subgroup { number = max(0, value) } else { number = 0 }
        if groupNames[side] == name, schedules[side] != nil, errors[side] == nil {
            subgroups[side] = number
            await rebuild()
            return
        }
        groupNames[side] = name
        subgroups[side] = number
        schedules[side] = nil
        await load(side)
    }

    func load(_ side: Int, force: Bool = false) async {
        let name = groupNames[side]
        guard !name.isEmpty else { return }
        let revision = UUID()
        revisions[side] = revision
        loading[side] = true
        errors[side] = nil
        defer { if revisions[side] == revision { loading[side] = false } }
        do {
            let result = try await api.fetchGroupSchedule(groupNumber: name, preferCachedResponse: !force)
            guard !Task.isCancelled, revisions[side] == revision else { return }
            if let returnedGroup = result.group?.name.nilIfBlank, returnedGroup != name {
                throw URLError(.badServerResponse)
            }
            schedules[side] = result
        } catch {
            guard !Task.isCancelled, revisions[side] == revision else { return }
            errors[side] = error.localizedDescription
        }
        await rebuild()
    }

    func rebuild() async {
        let revision = UUID()
        presentationRevision = revision
        let responses = schedules.map { response in
            response.map { ScheduleComparisonBuilder.Input(response: $0) }
        }
        let filters = subgroups
        let range = dateRange
        let failed = errors.map { $0 != nil }
        let output = await Task.detached(priority: .userInitiated) {
            ScheduleComparisonBuilder.build(responses: responses, subgroups: filters, range: range, failed: failed)
        }.value
        guard !Task.isCancelled, presentationRevision == revision, subgroups == filters else { return }
        calendarDays = output.days
        activeDates = output.activeDates
        commonWindows = output.windows
        let canAdvance = schedules.allSatisfy { $0 != nil } && !failed.contains(true)
        show(canAdvance ? activeDates.first { $0 >= startDate } ?? startDate : startDate)
    }
}

enum ScheduleComparisonBuilder {
    struct Input: Sendable {
        let orderedDays: [StudyDaySchedule]
        let startDate: Date?
        let endDate: Date?
        let exams: [DisciplineSchedule]
        let examStart: Date?
        let examEnd: Date?

        @MainActor
        init(response: PublicScheduleResponse) {
            orderedDays = response.orderedDays
            startDate = response.startDate
            endDate = response.endDate
            exams = response.exams
            examStart = response.startExamsDate
            examEnd = response.endExamsDate
        }
    }

    struct Result: Sendable {
        let days: [[Date: ScheduleComparisonDay]]
        let activeDates: [Date]
        let windows: [Date: [String]]
    }

    nonisolated static func build(
        responses: [Input?], subgroups: [Int], range: ClosedRange<Date>, failed: [Bool]
    ) -> Result {
        let calendar = Calendar.current
        let dates = (0 ... (calendar.dateComponents([.day], from: range.lowerBound, to: range.upperBound).day ?? 0))
            .compactMap { calendar.date(byAdding: .day, value: $0, to: range.lowerBound) }
        let columns = responses.indices.map { side in
            column(responses[side], subgroup: subgroups[side], failed: failed[side], dates: dates, calendar: calendar)
        }
        var windows: [Date: [String]] = [:]
        var active: [Date] = []
        for date in dates {
            guard let left = columns[0][date], let right = columns[1][date] else { continue }
            if !left.lessons.isEmpty || !right.lessons.isEmpty { active.append(date) }
            if !left.unavailable, !right.unavailable {
                windows[date] = freeWindows(left.lessons + right.lessons)
            }
        }
        return Result(days: columns, activeDates: active, windows: windows)
    }

    nonisolated private static func column(
        _ response: Input?, subgroup: Int, failed: Bool, dates: [Date], calendar: Calendar
    ) -> [Date: ScheduleComparisonDay] {
        func matches(_ lesson: DisciplineSchedule) -> Bool {
            subgroup == 0 || lesson.subgroup == 0 || lesson.subgroup == subgroup
        }
        let termStart = response?.startDate.map(calendar.startOfDay)
        let termEnd = response?.endDate.map(calendar.startOfDay)
        let examStart = response?.examStart.map(calendar.startOfDay)
        let examEnd = response?.examEnd.map(calendar.startOfDay)
        var lessons: [Date: [DisciplineSchedule]] = [:]
        if let response, let start = termStart, let end = termEnd, let first = dates.first, let last = dates.last {
            let input = ScheduleTimelineBuilder.Input(
                orderedDays: response.orderedDays.map {
                    StudyDaySchedule(weekday: $0.weekday, lessons: $0.lessons.filter(matches))
                }, startDate: start, endDate: end, selectedSubgroup: nil, includesOtherSubgroups: false
            )
            for day in ScheduleTimelineBuilder.buildTimeline(input: input, from: max(first, start), through: min(last, end)).days {
                lessons[day.date] = day.lessons
            }
        }
        for exam in response?.exams ?? [] where matches(exam) {
            if let date = exam.lessonDate {
                lessons[calendar.startOfDay(for: date), default: []].append(exam)
            } else if let start = exam.startLessonDate, let end = exam.endLessonDate, calendar.isDate(start, inSameDayAs: end) {
                lessons[calendar.startOfDay(for: start), default: []].append(exam)
            }
        }
        var result: [Date: ScheduleComparisonDay] = [:]
        for date in dates {
            let term = response?.orderedDays.isEmpty == false && termStart.map { date >= $0 } == true
                && termEnd.map { date <= $0 } == true
            let session = response?.exams.isEmpty == false && examStart.map { date >= $0 } == true
                && examEnd.map { date <= $0 } == true
            let items = (lessons[date] ?? []).sorted(by: DisciplineSchedule.sortingComparator)
            result[date] = ScheduleComparisonDay(
                date: date, lessons: items, unavailable: failed || (!term && !session && items.isEmpty)
            )
        }
        return result
    }

    /// Conservative: malformed lesson times make the day's availability unknown.
    nonisolated static func freeWindows(_ lessons: [DisciplineSchedule]) -> [String]? {
        var busy: [(Int, Int)] = []
        for lesson in lessons {
            guard let start = minutes(lesson.startLessonTime),
                  let end = minutes(lesson.endLessonTime), end > start else { return nil }
            busy.append((start, end))
        }
        var cursor = 8 * 60
        let limit = 22 * 60
        var result: [String] = []
        for interval in busy.sorted(by: { $0.0 < $1.0 }) {
            let start = max(8 * 60, min(limit, interval.0))
            let end = max(8 * 60, min(limit, interval.1))
            if start - cursor >= 30 { result.append("\(time(cursor))–\(time(start))") }
            cursor = max(cursor, end)
        }
        if limit - cursor >= 30 { result.append("\(time(cursor))–\(time(limit))") }
        return result
    }

    private struct TimedLesson {
        let start: Int
        let end: Int
        let side: Int
        let lesson: DisciplineSchedule
    }

    nonisolated static func rows(for days: [[ScheduleComparisonDay]], groups: [String]) -> [ScheduleComparisonRow] {
        guard let left = days.first?.first, let right = days.last?.first else { return [] }
        let all = [left.lessons, right.lessons].enumerated().flatMap { side, lessons in
            lessons.compactMap { lesson -> TimedLesson? in
                guard let start = minutes(lesson.startLessonTime),
                      let end = minutes(lesson.endLessonTime), end > start else { return nil }
                return TimedLesson(start: start, end: end, side: side, lesson: lesson)
            }
        }.sorted { $0.start < $1.start }
        var result: [ScheduleComparisonRow] = []
        for item in all {
            if let last = result.last, item.start < last.end {
                var merged = last
                merged.end = max(last.end, item.end)
                merged.lessons[item.side].append(item.lesson)
                result[result.count - 1] = merged
            } else {
                var lessons: [[DisciplineSchedule]] = [[], []]
                lessons[item.side] = [item.lesson]
                result.append(ScheduleComparisonRow(start: item.start, end: item.end, lessons: lessons))
            }
        }
        for index in result.indices {
            var right = result[index].lessons[1]
            var left: [DisciplineSchedule] = []
            for lesson in result[index].lessons[0] {
                if let match = right.firstIndex(where: { shared(lesson, $0, groups: groups) }) {
                    result[index].sharedLessons.append(lesson)
                    right.remove(at: match)
                } else {
                    left.append(lesson)
                }
            }
            result[index].lessons = [left, right]
        }
        return result
    }

    nonisolated private static func shared(
        _ lhs: DisciplineSchedule, _ rhs: DisciplineSchedule, groups: [String]
    ) -> Bool {
        guard groups.count == 2,
              lhs.startLessonTime == rhs.startLessonTime, lhs.endLessonTime == rhs.endLessonTime,
              normalized(lhs.subject) == normalized(rhs.subject),
              lhs.lessonTypeAbbrev == rhs.lessonTypeAbbrev,
              lhs.subgroup == rhs.subgroup, lhs.note == rhs.note,
              !lhs.isAnnouncement, !rhs.isAnnouncement,
              Set(lhs.auditories) == Set(rhs.auditories),
              Set(lhs.employees.map(\.id)) == Set(rhs.employees.map(\.id)) else { return false }
        if groups[0] == groups[1] { return true }
        let leftGroups = Set(lhs.studentGroups.compactMap(\.name))
        let rightGroups = Set(rhs.studentGroups.compactMap(\.name))
        let listedTogether = Set(groups).isSubset(of: leftGroups) && Set(groups).isSubset(of: rightGroups)
        // Some group responses only list the requested group. Matching staff and room
        // at the same time provide an additional, conservative shared-class signal.
        let matchingStaffAndRoom = !lhs.employees.isEmpty && !lhs.auditories.isEmpty
        return listedTogether || matchingStaffAndRoom
    }

    nonisolated private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    nonisolated private static func minutes(_ value: String) -> Int? {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0 ... 23).contains(hour), (0 ... 59).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    nonisolated private static func time(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}

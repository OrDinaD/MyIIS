//
//  SessionScheduleWidgetDataStore.swift
//  MyIIS
//
import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

enum SessionScheduleWidgetEventKind: String, Codable, Sendable {
    case announcement
    case exam
    case consultation
    case other
}

struct SessionScheduleWidgetSnapshot: Codable, Sendable {
    let groupName: String
    let startDate: Date?
    let endDate: Date?
    let events: [Event]
    let updatedAt: Date

    struct Event: Codable, Identifiable, Sendable {
        let id: String
        let date: Date?
        let startTime: String
        let endTime: String
        let title: String
        let subtitle: String?
        let location: String?
        let lessonType: String?
        let kind: SessionScheduleWidgetEventKind
        var subgroup: Int?
        var teacherName: String?
        var teacherPhotoLink: String?

        init(
            id: String,
            date: Date?,
            startTime: String,
            endTime: String,
            title: String,
            subtitle: String?,
            location: String?,
            lessonType: String?,
            kind: SessionScheduleWidgetEventKind,
            subgroup: Int? = nil,
            teacherName: String? = nil,
            teacherPhotoLink: String? = nil
        ) {
            self.id = id
            self.date = date
            self.startTime = startTime
            self.endTime = endTime
            self.title = title
            self.subtitle = subtitle
            self.location = location
            self.lessonType = lessonType
            self.kind = kind
            self.subgroup = subgroup
            self.teacherName = teacherName
            self.teacherPhotoLink = teacherPhotoLink
        }

        nonisolated var presentationIdentity: String {
            let dateComponent = date.map { String($0.timeIntervalSinceReferenceDate.bitPattern) } ?? "nil"
            let components = [
                dateComponent,
                startTime,
                endTime,
                title,
                subtitle ?? "",
                location ?? "",
                lessonType ?? "",
                kind.rawValue,
                subgroup.map(String.init) ?? "",
                teacherName ?? ""
            ]
            return components
                .map { "\($0.utf8.count):\($0)" }
                .joined(separator: "|")
        }
    }

    nonisolated func removingDuplicateEvents() -> Self {
        var seenIdentities = Set<String>()
        let uniqueEvents = events.filter { event in
            seenIdentities.insert(event.presentationIdentity).inserted
        }
        guard uniqueEvents.count != events.count else { return self }
        return Self(
            groupName: groupName,
            startDate: startDate,
            endDate: endDate,
            events: uniqueEvents,
            updatedAt: updatedAt
        )
    }
}

enum ScheduleWidgetTimelinePolicy {
    static let maximumEntries = 64

    static func makeDates(
        snapshot: SessionScheduleWidgetSnapshot?,
        from now: Date,
        calendar: Calendar = .current
    ) -> [Date] {
        guard let snapshot else { return [now] }

        var dates: Set<Date> = [now]
        for event in snapshot.events {
            guard let interval = event.interval(calendar: calendar),
                  interval.end >= now else {
                continue
            }
            dates.insert(interval.start)
            dates.insert(interval.end)
        }

        return dates
            .filter { $0 >= now }
            .sorted()
            .prefix(maximumEntries)
            .map { $0 }
    }

    static func nextRefreshDate(
        snapshot: SessionScheduleWidgetSnapshot?,
        from now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date {
        let fallbackMinutes = snapshot == nil ? 30 : 120
        let fallback = calendar.date(byAdding: .minute, value: fallbackMinutes, to: now)
            ?? now.addingTimeInterval(TimeInterval(fallbackMinutes * 60))

        guard let snapshot else { return fallback }
        let nextBoundary = snapshot.events
            .flatMap { event -> [Date] in
                guard let interval = event.interval(calendar: calendar) else { return [] }
                return [interval.start, interval.end]
            }
            .filter { $0 > now }
            .sorted()
            .first

        guard let nextBoundary else { return fallback }
        return min(nextBoundary, fallback)
    }

    static func makeTimelineEntries<Entry>(
        snapshot: SessionScheduleWidgetSnapshot?,
        from now: Date = Date(),
        calendar: Calendar = .current,
        entryBuilder: (Date, SessionScheduleWidgetSnapshot?) -> Entry
    ) -> (entries: [Entry], nextRefresh: Date) {
        let dates = makeDates(snapshot: snapshot, from: now, calendar: calendar)
        let entries = dates.map { entryBuilder($0, snapshot) }
        let nextRefresh = nextRefreshDate(snapshot: snapshot, from: now, calendar: calendar)
        return (entries, nextRefresh)
    }
}

public enum WatchScheduleTransfer {
    public nonisolated static let snapshotKey = "classScheduleSnapshot"
    public nonisolated static let clearKey = "clearClassScheduleSnapshot"
}

enum SessionScheduleWidgetConstants {
    static let kind = "com.OrDinaD.MyIIS.sessionSchedule"
}

enum ClassScheduleWidgetConstants {
    static let kind = "com.OrDinaD.MyIIS.classSchedule"
}

struct ScheduleMidPairBreak: Equatable, Sendable {
    let startTime: String
    let endTime: String

    var compactText: String {
        "\(startTime)–\(endTime)"
    }
}

enum ScheduleMidPairBreakCalculator {
    nonisolated static func resolve(startTime: String, endTime: String) -> ScheduleMidPairBreak? {
        guard let startMinutes = minutes(from: startTime),
              let endMinutes = minutes(from: endTime),
              endMinutes > startMinutes else {
            return nil
        }

        let duration = endMinutes - startMinutes
        let teachingMinutes = duration - 5
        guard teachingMinutes > 0,
              teachingMinutes.isMultiple(of: 2) else {
            return nil
        }

        let academicHour = teachingMinutes / 2
        guard academicHour == 40 || academicHour == 45 else { return nil }

        let breakStart = startMinutes + academicHour
        return ScheduleMidPairBreak(
            startTime: formatted(minutes: breakStart),
            endTime: formatted(minutes: breakStart + 5)
        )
    }

    private nonisolated static func minutes(from value: String) -> Int? {
        let components = value.split(separator: ":")
        guard components.count == 2,
              let hours = Int(components[0]),
              let minutes = Int(components[1]),
              (0 ... 23).contains(hours),
              (0 ... 59).contains(minutes) else {
            return nil
        }
        return hours * 60 + minutes
    }

    private nonisolated static func formatted(minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}

public enum ScheduleCardDensity: String, CaseIterable, Identifiable, Codable, Sendable {
    case regular
    case compact

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .regular: return NSLocalizedString("schedule_density_regular", value: "Стандартная", comment: "")
        case .compact: return NSLocalizedString("schedule_density_compact", value: "Компактная", comment: "")
        }
    }
}

public enum ScheduleOtherSubgroupDisplay: String, CaseIterable, Identifiable, Codable, Sendable {
    case full
    case compact
    case hidden

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .full: return NSLocalizedString("schedule_other_subgroup_full", value: "Показывать полностью", comment: "")
        case .compact: return NSLocalizedString("schedule_other_subgroup_compact", value: "Показывать компактно", comment: "")
        case .hidden: return NSLocalizedString("schedule_other_subgroup_hidden", value: "Скрывать", comment: "")
        }
    }
}

enum ScheduleDisplayPreferences {
    static let showsMidPairBreaksKey = "schedule.display.showsMidPairBreaks"
    static let hidePastLessonsKey = "schedule.display.hidePastLessons"
    static let cardDensityKey = "schedule.display.cardDensity"
    static let otherSubgroupDisplayKey = "schedule.display.otherSubgroup"
    static let lessonTrackingEnabledKey = "schedule.display.lessonTrackingEnabled"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: AppGroup.identifier) ?? .standard
    }

    static var showsMidPairBreaks: Bool {
        defaults.bool(forKey: showsMidPairBreaksKey)
    }

    static var hidePastLessons: Bool {
        if defaults.object(forKey: hidePastLessonsKey) == nil {
            return true
        }
        return defaults.bool(forKey: hidePastLessonsKey)
    }

    static var cardDensity: ScheduleCardDensity {
        if let raw = defaults.string(forKey: cardDensityKey), let density = ScheduleCardDensity(rawValue: raw) {
            return density
        }
        return .regular
    }

    static var otherSubgroupDisplay: ScheduleOtherSubgroupDisplay {
        if let raw = defaults.string(forKey: otherSubgroupDisplayKey), let option = ScheduleOtherSubgroupDisplay(rawValue: raw) {
            return option
        }
        return .compact
    }

    static func reloadClassScheduleWidget() {
#if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: ClassScheduleWidgetConstants.kind)
        WidgetCenter.shared.reloadTimelines(ofKind: SessionScheduleWidgetConstants.kind)
#endif
    }
}

enum SessionScheduleWidgetDateFormatting {
    nonisolated static func numericDateText(
        from date: Date,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.dateStyle = .short
        formatter.timeStyle = .none

        return "\(formatter.string(from: date))(\(weekdayShortText(from: date, locale: locale, calendar: calendar).capitalized))"
    }

    private nonisolated static func weekdayShortText(
        from date: Date,
        locale: Locale,
        calendar: Calendar
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        let weekdays = formatter.shortWeekdaySymbols ?? []
        let index = calendar.component(.weekday, from: date) - 1
        guard weekdays.indices.contains(index) else { return "" }
        return weekdays[index]
    }
}

enum SessionScheduleWidgetPresentation {
    nonisolated static func accessoryStatus(
        for event: SessionScheduleWidgetSnapshot.Event,
        at date: Date,
        calendar: Calendar = .current
    ) -> String {
        if event.isActive(at: date, calendar: calendar) {
            return String(format: String(localized: "До %@"), event.endTime)
        }
        return String(format: String(localized: "В %@"), event.startTime)
    }

    nonisolated static func accessorySubtitle(
        for event: SessionScheduleWidgetSnapshot.Event
    ) -> String {
        normalizedLocation(event.location)
            ?? nonEmpty(event.lessonType)
            ?? event.endTime
    }

    nonisolated static func normalizedLocation(_ value: String?) -> String? {
        guard let value = nonEmpty(value) else { return nil }
        let normalized = value
            .replacingOccurrences(of: " к.", with: "")
            .replacingOccurrences(of: " к", with: "")
            .replacingOccurrences(of: " корпус", with: "")
            .replacingOccurrences(of: "Корпус ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? nil : normalized
    }

    private nonisolated static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

enum WidgetScheduleSelection {
    static let groupKey = "schedule.widget.customGroup"
    static let teacherIDKey = "schedule.widget.teacherID"
    static let teacherNameKey = "schedule.widget.teacherName"
    static let accountGroupKey = "schedule.widget.accountGroup"

    static var defaults: UserDefaults { ScheduleDisplayPreferences.defaults }

    struct Target: Equatable {
        let group: String?
        let teacherID: String?
        let title: String?
    }

    static func target(in defaults: UserDefaults) -> Target {
        if let teacher = nonEmpty(defaults.string(forKey: teacherIDKey)),
           let name = nonEmpty(defaults.string(forKey: teacherNameKey)) {
            return Target(group: nil, teacherID: teacher, title: name)
        }
        let group = nonEmpty(defaults.string(forKey: groupKey))
            ?? nonEmpty(defaults.string(forKey: accountGroupKey))
        return Target(group: group, teacherID: nil, title: group)
    }

    @discardableResult
    static func updateAccountGroup(_ group: String?, in defaults: UserDefaults) -> Bool {
        let before = target(in: defaults)
        let normalized = nonEmpty(group)
        let previous = nonEmpty(defaults.string(forKey: accountGroupKey))
        defaults.set(normalized, forKey: accountGroupKey)
        if previous != nil, previous != normalized {
            defaults.removeObject(forKey: groupKey)
            defaults.removeObject(forKey: teacherIDKey)
            defaults.removeObject(forKey: teacherNameKey)
        }
        if nonEmpty(defaults.string(forKey: groupKey)) == nil,
           nonEmpty(defaults.string(forKey: teacherIDKey)) == nil {
            defaults.set(normalized, forKey: groupKey)
        }
        return before != target(in: defaults)
    }

    static func useAccountGroup(in defaults: UserDefaults) {
        defaults.set(nonEmpty(defaults.string(forKey: accountGroupKey)), forKey: groupKey)
        defaults.removeObject(forKey: teacherIDKey)
        defaults.removeObject(forKey: teacherNameKey)
    }

    static func accepts(_ title: String, in defaults: UserDefaults) -> Bool {
        #if os(watchOS)
        // The paired phone already validates the source before sending a snapshot.
        guard let expected = target(in: defaults).title else { return true }
        #else
        guard let expected = target(in: defaults).title else { return false }
        #endif
        return title == expected
    }

    static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}

enum ScheduleWidgetDataStore {
    enum ScheduleType: Sendable {
        case session
        case `class`

        var key: String {
            switch self {
            case .session: return "session_schedule_widget_snapshot_v1"
            case .class: return "class_schedule_widget_snapshot_v2"
            }
        }

        var widgetKind: String {
            switch self {
            case .session: return SessionScheduleWidgetConstants.kind
            case .class: return ClassScheduleWidgetConstants.kind
            }
        }
    }

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: AppGroup.identifier) ?? .standard
    }

    static func save(_ snapshot: SessionScheduleWidgetSnapshot, for type: ScheduleType) {
        save(snapshot, key: type.key, widgetKind: type.widgetKind)
    }

    static func loadSnapshot(for type: ScheduleType) -> SessionScheduleWidgetSnapshot? {
        load(key: type.key)
    }

    static func clear(for type: ScheduleType) {
        clear(key: type.key, widgetKind: type.widgetKind)
    }

    static func save(_ snapshot: SessionScheduleWidgetSnapshot, key: String, widgetKind: String) {
        guard let defaults, WidgetScheduleSelection.accepts(snapshot.groupName, in: defaults) else { return }
        do {
            let data = try JSONEncoder().encode(snapshot.removingDuplicateEvents())
            _ = UserDefaultsPayloadStore.save(data, forKey: key, in: defaults)
#if canImport(WidgetKit)
            WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
#endif
        } catch {
            #if DEBUG
            print("Failed to encode SessionScheduleWidgetSnapshot: \(error)")
            #endif
        }
    }

    static func load(key: String) -> SessionScheduleWidgetSnapshot? {
        guard let defaults else { return nil }
        if let data = defaults.data(forKey: key) ?? UserDefaultsPayloadStore.load(forKey: key, from: defaults) {
            guard let snapshot = try? JSONDecoder().decode(SessionScheduleWidgetSnapshot.self, from: data),
                  WidgetScheduleSelection.accepts(snapshot.groupName, in: defaults) else { return nil }
            return snapshot.removingDuplicateEvents()
        }
        return nil
    }

    static func clear(key: String, widgetKind: String) {
        guard let defaults else { return }
        defaults.removeObject(forKey: key)
        UserDefaultsPayloadStore.clear(forKey: key, from: defaults)
#if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
#endif
    }
}

enum SessionScheduleWidgetDataStore {
    static func save(_ snapshot: SessionScheduleWidgetSnapshot) {
        ScheduleWidgetDataStore.save(snapshot, for: .session)
    }

    static func loadSnapshot() -> SessionScheduleWidgetSnapshot? {
        ScheduleWidgetDataStore.loadSnapshot(for: .session)
    }

    static func clear() {
        ScheduleWidgetDataStore.clear(for: .session)
    }
}

enum ClassScheduleWidgetDataStore {
    static func save(_ snapshot: SessionScheduleWidgetSnapshot) {
        ScheduleWidgetDataStore.save(snapshot, for: .class)
    }

    static func loadSnapshot() -> SessionScheduleWidgetSnapshot? {
        ScheduleWidgetDataStore.loadSnapshot(for: .class)
    }

    static func clear() {
        ScheduleWidgetDataStore.clear(for: .class)
    }
}

extension SessionScheduleWidgetSnapshot.Event {
    nonisolated func interval(calendar: Calendar = .current) -> DateInterval? {
        guard let date else { return nil }

        func makeDate(from time: String) -> Date? {
            let rawParts = time.split(separator: ":", omittingEmptySubsequences: false)
            guard rawParts.count == 2,
                  let hour = Int(rawParts[0]), let minute = Int(rawParts[1]),
                  (0 ... 23).contains(hour), (0 ... 59).contains(minute),
                  date.timeIntervalSinceReferenceDate.isFinite else { return nil }

            var components = calendar.dateComponents([.year, .month, .day], from: date)
            components.hour = hour
            components.minute = minute
            return calendar.date(from: components)
        }

        guard let start = makeDate(from: startTime),
              let end = makeDate(from: endTime),
              end > start else {
            return nil
        }

        return DateInterval(start: start, end: end)
    }

    nonisolated func progress(at now: Date, calendar: Calendar = .current) -> CGFloat? {
        guard let interval = interval(calendar: calendar) else { return nil }

        if now < interval.start { return 0 }
        if now >= interval.end { return 1 }

        let value = now.timeIntervalSince(interval.start) / interval.duration
        return CGFloat(min(max(value, 0), 1))
    }

    nonisolated func isActive(at now: Date, calendar: Calendar = .current) -> Bool {
        guard let interval = interval(calendar: calendar) else { return false }
        return interval.contains(now)
    }

    nonisolated func isUpcoming(at referenceDate: Date, calendar: Calendar = .current) -> Bool {
        if let interval = interval(calendar: calendar) {
            return interval.end >= referenceDate
        }
        guard let date else { return false }
        let eventDay = calendar.startOfDay(for: date)
        let referenceDay = calendar.startOfDay(for: referenceDate)
        return eventDay >= referenceDay
    }
}

extension SessionScheduleWidgetSnapshot {
    nonisolated func upcomingEvents(
        at date: Date = Date(),
        calendar: Calendar = .current
    ) -> [Event] {
        events.filter { event in
            event.isUpcoming(at: date, calendar: calendar)
        }
    }

    nonisolated func activeEvent(
        at date: Date = Date(),
        calendar: Calendar = .current
    ) -> Event? {
        events.first { $0.isActive(at: date, calendar: calendar) }
    }

    nonisolated func nextUpcomingEvent(
        after date: Date = Date(),
        calendar: Calendar = .current
    ) -> Event? {
        events
            .filter { ($0.interval(calendar: calendar)?.start ?? $0.date ?? .distantPast) > date }
            .sorted {
                ($0.interval(calendar: calendar)?.start ?? .distantFuture) <
                ($1.interval(calendar: calendar)?.start ?? .distantFuture)
            }
            .first
    }
}

public extension Notification.Name {
    static let scheduleResetToDefaultGroup = Notification.Name("scheduleResetToDefaultGroup")
}

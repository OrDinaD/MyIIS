import Foundation
import SwiftUI

// MARK: - Snapshot & Event Models

enum WatchWidgetEventKind: String, Codable, Sendable {
    case announcement
    case exam
    case consultation
    case other
}

struct WatchWidgetEvent: Codable, Identifiable, Sendable {
    typealias Kind = WatchWidgetEventKind

    let id: String
    let date: Date?
    let startTime: String
    let endTime: String
    let title: String
    let subtitle: String?
    let location: String?
    let lessonType: String?
    let kind: Kind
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
        kind: Kind,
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

    func interval(calendar: Calendar = .current) -> DateInterval? {
        guard let date else { return nil }
        let startParts = startTime.split(separator: ":").compactMap { Int($0) }
        let endParts = endTime.split(separator: ":").compactMap { Int($0) }
        guard startParts.count == 2, endParts.count == 2 else { return nil }

        var startComponents = calendar.dateComponents([.year, .month, .day], from: date)
        startComponents.hour = startParts[0]
        startComponents.minute = startParts[1]
        guard let start = calendar.date(from: startComponents) else { return nil }

        var endComponents = startComponents
        endComponents.hour = endParts[0]
        endComponents.minute = endParts[1]
        guard var end = calendar.date(from: endComponents) else { return nil }

        if end <= start {
            guard let nextDayEnd = calendar.date(byAdding: .day, value: 1, to: end) else { return nil }
            end = nextDayEnd
        }

        return DateInterval(start: start, end: end)
    }

    func isCurrent(at date: Date, calendar: Calendar = .current) -> Bool {
        interval(calendar: calendar)?.contains(date) == true
    }

    func progress(at date: Date, calendar: Calendar = .current) -> Double {
        guard let interval = interval(calendar: calendar) else { return 0 }
        if date <= interval.start { return 0 }
        if date >= interval.end { return 1 }
        return date.timeIntervalSince(interval.start) / interval.duration
    }

    func shortLocation() -> String? {
        guard let location, !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        var text = location.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix(" к.") {
            text = String(text.dropLast(" к.".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if text.hasSuffix(" к") {
            text = String(text.dropLast(" к".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if text.hasSuffix(" корп.") {
            text = String(text.dropLast(" корп.".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if text.hasSuffix(" корпус") {
            text = String(text.dropLast(" корпус".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text.isEmpty ? nil : text
    }

    var accentColor: Color {
        let raw = (lessonType ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if raw.contains("лк") || raw.contains("лек") {
            return Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255)
        } else if raw.contains("пз") || raw.contains("прак") {
            return Color(red: 255 / 255, green: 59 / 255, blue: 48 / 255)
        } else if raw.contains("лр") || raw.contains("лаб") {
            return Color(red: 255 / 255, green: 204 / 255, blue: 0 / 255)
        } else if raw.contains("конс") {
            return Color(red: 175 / 255, green: 82 / 255, blue: 222 / 255)
        } else if raw.contains("экз") || raw.contains("зач") {
            return Color(red: 255 / 255, green: 45 / 255, blue: 85 / 255)
        }
        return Color(red: 90 / 255, green: 200 / 255, blue: 250 / 255)
    }

    var lessonIcon: String {
        let raw = (lessonType ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if raw.contains("лк") || raw.contains("лек") {
            return "book.pages.fill"
        } else if raw.contains("пз") || raw.contains("прак") {
            return "pencil.and.ruler.fill"
        } else if raw.contains("лр") || raw.contains("лаб") {
            return "flask.fill"
        } else if raw.contains("конс") {
            return "person.2.wave.2.fill"
        } else if raw.contains("экз") || raw.contains("зач") {
            return "graduationcap.fill"
        }
        return "calendar"
    }
}

struct WatchWidgetSnapshot: Codable, Sendable {
    typealias Event = WatchWidgetEvent

    let groupName: String
    let startDate: Date?
    let endDate: Date?
    let events: [Event]
    let updatedAt: Date

    func relevantEvent(at date: Date, calendar: Calendar = .current) -> Event? {
        let active = events.first { $0.isCurrent(at: date, calendar: calendar) }
        if let active { return active }

        return events
            .compactMap { event -> (Event, Date)? in
                guard let start = event.interval(calendar: calendar)?.start, start > date else {
                    return nil
                }
                return (event, start)
            }
            .sorted { $0.1 < $1.1 }
            .first?
            .0
    }

    func activeEvent(at date: Date, calendar: Calendar = .current) -> Event? {
        events.first { $0.isCurrent(at: date, calendar: calendar) }
    }

    func nextUpcomingEvent(after date: Date, calendar: Calendar = .current) -> Event? {
        events
            .compactMap { event -> (Event, Date)? in
                guard let start = event.interval(calendar: calendar)?.start, start > date else {
                    return nil
                }
                return (event, start)
            }
            .sorted { $0.1 < $1.1 }
            .first?
            .0
    }

    func upcomingEvents(at date: Date, calendar: Calendar = .current) -> [Event] {
        events
            .filter { ($0.interval(calendar: calendar)?.end ?? $0.date ?? .distantPast) >= date }
            .sorted {
                let leftStart = $0.interval(calendar: calendar)?.start ?? $0.date ?? .distantFuture
                let rightStart = $1.interval(calendar: calendar)?.start ?? $1.date ?? .distantFuture
                return leftStart < rightStart
            }
    }

    static func placeholder(now: Date = .now) -> WatchWidgetSnapshot {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .minute, value: -25, to: now) ?? now
        let end = calendar.date(byAdding: .minute, value: 55, to: now) ?? now
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return WatchWidgetSnapshot(
            groupName: "420603",
            startDate: now,
            endDate: now,
            events: [
                Event(
                    id: "preview-current",
                    date: now,
                    startTime: formatter.string(from: start),
                    endTime: formatter.string(from: end),
                    title: "АМД",
                    subtitle: "Лекция",
                    location: "409-1 к.",
                    lessonType: "Лекция",
                    kind: .other
                )
            ],
            updatedAt: now
        )
    }

    static func upcomingPlaceholder(now: Date = .now) -> WatchWidgetSnapshot {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .minute, value: 35, to: now) ?? now
        let end = calendar.date(byAdding: .minute, value: 115, to: now) ?? now
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return WatchWidgetSnapshot(
            groupName: "420603",
            startDate: now,
            endDate: now,
            events: [
                Event(
                    id: "preview-upcoming",
                    date: now,
                    startTime: formatter.string(from: start),
                    endTime: formatter.string(from: end),
                    title: "Базы данных",
                    subtitle: "Практика",
                    location: "305-4",
                    lessonType: "ПЗ",
                    kind: .other
                )
            ],
            updatedAt: now
        )
    }
}

// MARK: - Store

enum WatchWidgetStore {
    static let appGroupIdentifier = "group.com.OrDinaD.MyIIS"
    static let snapshotKey = "watch_class_schedule_snapshot_v1"

    static func load() -> WatchWidgetSnapshot? {
        guard FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) != nil,
        let defaults = UserDefaults(suiteName: appGroupIdentifier),
        let data = defaults.data(forKey: snapshotKey) else {
            return nil
        }
        return try? JSONDecoder().decode(WatchWidgetSnapshot.self, from: data)
    }
}

import AppIntents
import SwiftUI
import WidgetKit
#if canImport(RelevanceKit)
import RelevanceKit
#endif

// MARK: - Entry & Timeline Provider

struct ScheduleWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchWidgetSnapshot?

    var relevance: TimelineEntryRelevance? {
        guard let event = snapshot?.relevantEvent(at: date),
              let interval = event.interval() else {
            return nil
        }

        if interval.contains(date) {
            return TimelineEntryRelevance(score: 100, duration: max(interval.end.timeIntervalSince(date), 60))
        }

        let leadTime = interval.start.timeIntervalSince(date)
        guard leadTime <= 45 * 60, leadTime >= 0 else { return nil }
        return TimelineEntryRelevance(score: 80, duration: leadTime + interval.duration)
    }

    var currentEvent: WatchWidgetSnapshot.Event? {
        snapshot?.relevantEvent(at: date)
    }
}

struct ScheduleWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScheduleWidgetEntry {
        ScheduleWidgetEntry(date: .now, snapshot: .placeholder())
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (ScheduleWidgetEntry) -> Void
    ) {
        completion(
            ScheduleWidgetEntry(
                date: .now,
                snapshot: context.isPreview ? .placeholder() : WatchWidgetStore.load()
            )
        )
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<ScheduleWidgetEntry>) -> Void
    ) {
        let now = Date()
        let snapshot = WatchWidgetStore.load()
        var dates: Set<Date> = [now]

        for event in snapshot?.events ?? [] {
            guard let interval = event.interval() else { continue }
            if interval.start >= now {
                dates.insert(interval.start)
                let lead45 = interval.start.addingTimeInterval(-45 * 60)
                if lead45 >= now { dates.insert(lead45) }
                let lead15 = interval.start.addingTimeInterval(-15 * 60)
                if lead15 >= now { dates.insert(lead15) }
            }
            if interval.end >= now {
                dates.insert(interval.end)
            }
        }

        let entries = dates
            .filter { $0 >= now }
            .sorted()
            .prefix(64)
            .map { ScheduleWidgetEntry(date: $0, snapshot: snapshot) }

        let nextBoundary = dates.filter { $0 > now }.min()
        let fallback = Calendar.current.date(byAdding: .hour, value: 6, to: now)
            ?? now.addingTimeInterval(6 * 60 * 60)
        completion(Timeline(entries: Array(entries), policy: .after(nextBoundary ?? fallback)))
    }

#if os(watchOS)
    @available(watchOS 11.0, iOS 18.0, *)
    func relevance() async -> WidgetRelevance<Void> {
        let now = Date()
        let snapshot = WatchWidgetStore.load()
        let relevances = (snapshot?.events ?? []).compactMap { event -> WidgetRelevanceAttribute<Void>? in
            guard let interval = event.interval() else { return nil }
            guard interval.end > now else { return nil }
            return WidgetRelevanceAttribute(
                context: .date(interval.start)
            )
        }
        return WidgetRelevance(relevances)
    }
#endif
}

// MARK: - 1. Main Adaptive Schedule Widget View

struct ScheduleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScheduleWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularContent
            case .accessoryInline:
                inlineContent
#if os(watchOS)
            case .accessoryCorner:
                cornerContent
#endif
            default:
                rectangularContent
            }
        }
        .privacySensitive()
        .containerBackground(.fill.tertiary, for: .widget)
    }

    // MARK: - Rectangular

    private var rectangularContent: some View {
        Group {
            if let event = entry.currentEvent {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 4) {
                        Image(systemName: event.isCurrent(at: entry.date) ? "clock.fill" : "calendar")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(event.isCurrent(at: entry.date) ? event.accentColor : Color.orange)
                            .widgetAccentable()

                        statusTimeText(event)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        statusBadge(event)
                    }

                    Text(event.title)
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    let details = detailsString(for: event)
                    if !details.isEmpty {
                        Text(details)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .widgetAccentable()

                    Text("watch_widget_no_events")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
    }

    // MARK: - Circular

    private var circularContent: some View {
        Group {
            if let event = entry.currentEvent {
                CircularScheduleDetails(event: event)
            } else {
                Image(systemName: "checkmark.circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .widgetAccentable()
                    .accessibilityLabel(Text("watch_widget_no_events"))
            }
        }
    }

    // MARK: - Inline

    private var inlineContent: some View {
        Group {
            if let event = entry.currentEvent {
                Text("\(event.startTime) \(event.title)")
                    .lineLimit(1)
            } else {
                Text("watch_widget_no_events_short")
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Corner (watchOS)

#if os(watchOS)
    private var cornerContent: some View {
        Group {
            if let event = entry.currentEvent {
                Text(event.isCurrent(at: entry.date) ? event.endTime : event.startTime)
                    .font(.headline.monospacedDigit())
                    .widgetLabel {
                        if let loc = event.shortLocation() {
                            Text("\(event.title) · \(loc)")
                        } else {
                            Text(event.title)
                        }
                    }
            } else {
                Image(systemName: "checkmark.circle")
                    .widgetLabel {
                        Text("watch_widget_no_events_short")
                    }
            }
        }
        .widgetAccentable()
    }
#endif

    // MARK: - Helpers

    @ViewBuilder
    private func statusTimeText(_ event: WatchWidgetSnapshot.Event) -> some View {
        if event.isCurrent(at: entry.date) {
            Text("\(String(localized: "watch_widget_until")) \(event.endTime)")
        } else {
            Text("\(String(localized: "watch_widget_at")) \(event.startTime)")
        }
    }

    @ViewBuilder
    private func statusBadge(_ event: WatchWidgetSnapshot.Event) -> some View {
        if event.isCurrent(at: entry.date) {
            Text(String(localized: "watch_widget_current_class"))
                .font(.system(size: 9, weight: .bold))
                .padding(.horizontal, 4)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(event.accentColor.opacity(0.2)))
                .foregroundStyle(event.accentColor)
                .widgetAccentable()
        } else if let interval = event.interval(), interval.start.timeIntervalSince(entry.date) <= 45 * 60 {
            Text(String(localized: "watch_widget_soon"))
                .font(.system(size: 9, weight: .bold))
                .padding(.horizontal, 4)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(Color.orange.opacity(0.2)))
                .foregroundStyle(Color.orange)
                .widgetAccentable()
        } else {
            Text("\(event.startTime)–\(event.endTime)")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func detailsString(for event: WatchWidgetSnapshot.Event) -> String {
        [event.shortLocation(), event.lessonType]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

// Shared layout for the small circular slots on watch faces.
private struct CircularScheduleDetails: View {
    let event: WatchWidgetSnapshot.Event

    private var compactLessonType: String? {
        guard let type = event.lessonType?.trimmingCharacters(in: .whitespacesAndNewlines),
              !type.isEmpty else { return nil }
        switch type.lowercased() {
        case "лекция", "лк": return "ЛК"
        case "практика", "практическое занятие", "пз": return "ПЗ"
        case "лабораторная работа", "лабораторное занятие", "лр": return "ЛР"
        default: return type
        }
    }

    private var timeAndType: String {
        [compactLessonType, event.startTime]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(event.title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(event.accentColor)
                .widgetAccentable()
                .minimumScaleFactor(0.65)

            if let room = event.shortLocation() {
                Text(room)
                    .font(.system(size: 10, weight: .medium))
                    .minimumScaleFactor(0.75)
            }

            Text(timeAndType)
                .font(.system(size: 8, weight: .medium))
                .monospacedDigit()
                .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(event.title)
        .accessibilityValue(
            [event.location, event.lessonType, event.startTime]
                .compactMap { $0 }
                .joined(separator: ", ")
        )
    }
}

// MARK: - 2. Dedicated Next Class Widget View

struct NextClassWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScheduleWidgetEntry

    private var nextEvent: WatchWidgetSnapshot.Event? {
        entry.snapshot?.nextUpcomingEvent(after: entry.date)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularBody
            case .accessoryInline:
                inlineBody
#if os(watchOS)
            case .accessoryCorner:
                cornerBody
#endif
            default:
                circularBody
            }
        }
        .privacySensitive()
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var circularBody: some View {
        Group {
            if let event = nextEvent {
                CircularScheduleDetails(event: event)
            } else {
                Image(systemName: "checkmark.circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .widgetAccentable()
                    .accessibilityLabel(Text("watch_widget_no_events"))
            }
        }
    }

    private var inlineBody: some View {
        Group {
            if let event = nextEvent {
                Text("→ \(event.startTime) \(event.title)")
                    .lineLimit(1)
            } else {
                Text("watch_widget_no_events_short")
                    .lineLimit(1)
            }
        }
    }

#if os(watchOS)
    private var cornerBody: some View {
        Group {
            if let event = nextEvent {
                Text(event.startTime)
                    .font(.headline.monospacedDigit())
                    .widgetLabel {
                        if let loc = event.shortLocation() {
                            Text("→ \(event.title) · \(loc)")
                        } else {
                            Text("→ \(event.title)")
                        }
                    }
            } else {
                Image(systemName: "checkmark.circle")
                    .widgetLabel {
                        Text("watch_widget_no_events_short")
                    }
            }
        }
        .widgetAccentable()
    }
#endif
}

// MARK: - 3. Dedicated Classroom Widget View

struct ClassRoomWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScheduleWidgetEntry

    private var relevantEvent: WatchWidgetSnapshot.Event? {
        entry.currentEvent
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularBody
            case .accessoryInline:
                inlineBody
#if os(watchOS)
            case .accessoryCorner:
                cornerBody
#endif
            default:
                circularBody
            }
        }
        .privacySensitive()
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var circularBody: some View {
        Group {
            if let event = relevantEvent, let room = event.shortLocation() {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text(event.isCurrent(at: entry.date) ? String(localized: "watch_widget_current_class") : event.startTime)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(event.accentColor)
                            .widgetAccentable()

                        Text(room)
                            .font(.system(size: 13, weight: .black, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)

                        Text(event.lessonType?.uppercased() ?? event.title)
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(2)
                }
            } else {
                Image(systemName: "door.left.hand.open")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .widgetAccentable()
            }
        }
    }

    private var inlineBody: some View {
        Group {
            if let event = relevantEvent, let room = event.shortLocation() {
                Text("\(room) · \(event.title)")
                    .lineLimit(1)
            } else {
                Text("watch_widget_no_events_short")
                    .lineLimit(1)
            }
        }
    }

#if os(watchOS)
    private var cornerBody: some View {
        Group {
            if let event = relevantEvent, let room = event.shortLocation() {
                Text(room)
                    .font(.headline.weight(.heavy))
                    .widgetLabel {
                        Text("\(event.title) · \(event.startTime)")
                    }
            } else {
                Image(systemName: "door.left.hand.open")
                    .widgetLabel {
                        Text("watch_widget_no_events_short")
                    }
            }
        }
        .widgetAccentable()
    }
#endif
}

// MARK: - 4. Dedicated Class Progress Widget View

struct ClassProgressWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScheduleWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularBody
            case .accessoryInline:
                inlineBody
#if os(watchOS)
            case .accessoryCorner:
                cornerBody
#endif
            default:
                circularBody
            }
        }
        .privacySensitive()
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var circularBody: some View {
        Group {
            if let event = entry.currentEvent, event.isCurrent(at: entry.date), let interval = event.interval() {
                let progress = event.progress(at: entry.date)
                let remainingMinutes = max(0, Int(ceil(interval.end.timeIntervalSince(entry.date) / 60.0)))
                Gauge(value: progress, in: 0 ... 1) {
                    Image(systemName: event.lessonIcon)
                        .foregroundStyle(event.accentColor)
                } currentValueLabel: {
                    Text("\(remainingMinutes)m")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.7)
                }
                .gaugeStyle(.accessoryCircular)
                .tint(event.accentColor)
                .widgetAccentable()
            } else if let next = entry.snapshot?.nextUpcomingEvent(after: entry.date), let interval = next.interval() {
                let minutesUntil = max(0, Int(ceil(interval.start.timeIntervalSince(entry.date) / 60.0)))
                Gauge(value: 0, in: 0 ... 1) {
                    Image(systemName: "hourglass")
                } currentValueLabel: {
                    Text("+\(minutesUntil)m")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.7)
                }
                .gaugeStyle(.accessoryCircular)
                .widgetAccentable()
            } else {
                Image(systemName: "checkmark.circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .widgetAccentable()
            }
        }
    }

    private var inlineBody: some View {
        Group {
            if let event = entry.currentEvent, event.isCurrent(at: entry.date), let interval = event.interval() {
                let remainingMinutes = max(0, Int(ceil(interval.end.timeIntervalSince(entry.date) / 60.0)))
                Text("\(event.title): \(remainingMinutes)m")
                    .lineLimit(1)
            } else if let next = entry.snapshot?.nextUpcomingEvent(after: entry.date), let interval = next.interval() {
                let minutesUntil = max(0, Int(ceil(interval.start.timeIntervalSince(entry.date) / 60.0)))
                Text("+\(minutesUntil)m: \(next.title)")
                    .lineLimit(1)
            } else {
                Text("watch_widget_no_events_short")
                    .lineLimit(1)
            }
        }
    }

#if os(watchOS)
    private var cornerBody: some View {
        Group {
            if let event = entry.currentEvent, event.isCurrent(at: entry.date), let interval = event.interval() {
                let remainingMinutes = max(0, Int(ceil(interval.end.timeIntervalSince(entry.date) / 60.0)))
                Text("\(remainingMinutes)m")
                    .font(.headline.monospacedDigit())
                    .widgetLabel {
                        Text("\(event.title) · \(event.endTime)")
                    }
            } else if let next = entry.snapshot?.nextUpcomingEvent(after: entry.date) {
                Text(next.startTime)
                    .font(.headline.monospacedDigit())
                    .widgetLabel {
                        Text("→ \(next.title)")
                    }
            } else {
                Image(systemName: "checkmark.circle")
                    .widgetLabel {
                        Text("watch_widget_no_events_short")
                    }
            }
        }
        .widgetAccentable()
    }
#endif
}

#Preview("Расписание — круг", as: .accessoryCircular) {
    MyIISWatchWidget()
} timeline: {
    ScheduleWidgetEntry(date: .now, snapshot: .placeholder())
    ScheduleWidgetEntry(date: .now, snapshot: .upcomingPlaceholder())
    ScheduleWidgetEntry(date: .now, snapshot: nil)
}

#Preview("Следующая пара — круг", as: .accessoryCircular) {
    NextClassWatchWidget()
} timeline: {
    ScheduleWidgetEntry(date: .now, snapshot: .upcomingPlaceholder())
}

// MARK: - Widget Configurations

// 1. Adaptive Schedule Widget
struct MyIISWatchWidget: Widget {
    let kind = "com.OrDinaD.MyIIS.watch.schedule"

    private var supportedFamilies: [WidgetFamily] {
#if os(watchOS)
        [.accessoryRectangular, .accessoryCircular, .accessoryInline, .accessoryCorner]
#else
        [.accessoryRectangular, .accessoryCircular, .accessoryInline]
#endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScheduleWidgetProvider()) { entry in
            ScheduleWidgetView(entry: entry)
        }
        .configurationDisplayName("watch_widget_name")
        .description("watch_widget_description")
        .supportedFamilies(supportedFamilies)
    }
}

// 2. Next Class Widget
struct NextClassWatchWidget: Widget {
    let kind = "com.OrDinaD.MyIIS.watch.nextClass"

    private var supportedFamilies: [WidgetFamily] {
#if os(watchOS)
        [.accessoryCircular, .accessoryCorner, .accessoryInline]
#else
        [.accessoryCircular, .accessoryInline]
#endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScheduleWidgetProvider()) { entry in
            NextClassWidgetView(entry: entry)
        }
        .configurationDisplayName("watch_widget_next_class_name")
        .description("watch_widget_next_class_description")
        .supportedFamilies(supportedFamilies)
    }
}

// 3. Classroom Widget
struct ClassRoomWatchWidget: Widget {
    let kind = "com.OrDinaD.MyIIS.watch.classroom"

    private var supportedFamilies: [WidgetFamily] {
#if os(watchOS)
        [.accessoryCircular, .accessoryCorner, .accessoryInline]
#else
        [.accessoryCircular, .accessoryInline]
#endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScheduleWidgetProvider()) { entry in
            ClassRoomWidgetView(entry: entry)
        }
        .configurationDisplayName("watch_widget_room_name")
        .description("watch_widget_room_description")
        .supportedFamilies(supportedFamilies)
    }
}

// 4. Class Progress Widget
struct ClassProgressWatchWidget: Widget {
    let kind = "com.OrDinaD.MyIIS.watch.progress"

    private var supportedFamilies: [WidgetFamily] {
#if os(watchOS)
        [.accessoryCircular, .accessoryCorner, .accessoryInline]
#else
        [.accessoryCircular, .accessoryInline]
#endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScheduleWidgetProvider()) { entry in
            ClassProgressWidgetView(entry: entry)
        }
        .configurationDisplayName("watch_widget_progress_name")
        .description("watch_widget_progress_description")
        .supportedFamilies(supportedFamilies)
    }
}

//
//  FreeAuditoriesView.swift
//  MyIIS
//

import SwiftUI

@MainActor
struct FreeAuditoriesView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var selectedBuilding: BSUIRBuilding = .building4
    @State private var selectedSlot: Int = LessonTimeSlot.currentSlot(calendar: Self.minskCalendar)
    @State private var selectedDay: String = Self.currentDayName()
    @State private var weekNumber: Int?
    @State private var reloadCount = 0
    @State private var searchQuery: String = ""

    @State private var response: FreeAuditoriesResponse?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var activeRequest = UUID()
    @State private var displayedDate: String?

    private let service = FreeAuditoriesService.shared

    @ScaledMetric(relativeTo: .body) private var roomWidth = 74

    var body: some View {
        NavigationStack {
            List {
                filters
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                } else if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
                        Button(NSLocalizedString("common_retry", comment: "")) {
                            reloadCount += 1
                        }
                    }
                } else if let response {
                    results(response)
                }
            }
            .navigationTitle(NSLocalizedString("free_auditories_title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common_close", comment: "")) { dismiss() }
                }
            }
            .searchable(text: $searchQuery, prompt: Text(NSLocalizedString("free_auditories_search_prompt", comment: "")))
            .task(id: requestID) { await loadData() }
            .refreshable { await loadData() }
        }
    }

    private var filters: some View {
        Section {
            Picker(NSLocalizedString("rooms_building", comment: ""), selection: $selectedBuilding) {
                ForEach(BSUIRBuilding.allCases.sorted { $0.rawValue < $1.rawValue }) { building in
                    Text(building.rawValue).tag(building)
                }
            }
            Picker(NSLocalizedString("rooms_day", comment: ""), selection: $selectedDay) {
                ForEach(StudyWeekday.allCases) { day in
                    Text(day.localizedTitle).tag(day.rawValue)
                }
            }
            Picker(NSLocalizedString("rooms_slot", comment: ""), selection: $selectedSlot) {
                ForEach(LessonTimeSlot.allSlots) { slot in
                    Text("\(slot.slot) · \(slot.timeIntervalString)").tag(slot.slot)
                }
            }
            Picker(NSLocalizedString("services_schedule_week_filter", comment: ""), selection: $weekNumber) {
                Text(NSLocalizedString("rooms_current", comment: "")).tag(nil as Int?)
                ForEach(1 ... 4, id: \.self) { week in
                    Text(week.formatted()).tag(Optional(week))
                }
            }
        }
        .pickerStyle(.menu)
    }

    private func results(_ data: FreeAuditoriesResponse) -> some View {
        let rooms = filteredAuditories(data.freeAuditories)
        let suffix = "-\(data.building) к."
        return Section {
            if rooms.isEmpty {
                Text(NSLocalizedString(data.freeAuditories.isEmpty ? "rooms_full" : "rooms_not_found", comment: ""))
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: roomWidth), spacing: 8)], spacing: 16) {
                    ForEach(rooms, id: \.self) { name in
                        Text(name.hasSuffix(suffix) ? String(name.dropLast(suffix.count)) : name)
                            .font(.body.weight(.medium).monospacedDigit())
                            .accessibilityLabel(name)
                            .textSelection(.enabled)
                    }
                }
                .padding(.vertical, 8)
            }
        } header: {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(NSLocalizedString("rooms_free", comment: ""))
                    Text("\(rooms.count) / \(data.totalAuditories)")
                    Spacer()
                    Text(displayedDate ?? "")
                }
                VStack(alignment: .leading) {
                    Text(NSLocalizedString("rooms_free", comment: ""))
                    Text("\(rooms.count) / \(data.totalAuditories) · \(displayedDate ?? "")")
                }
            }
            .textCase(nil)
        } footer: {
            Text(NSLocalizedString("rooms_source", comment: ""))
        }
    }

    private func filteredAuditories(_ list: [String]) -> [String] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return list }
        return list.filter { $0.lowercased().contains(query) }
    }

    private var requestID: String {
        "\(selectedBuilding.rawValue)|\(selectedDay)|\(selectedSlot)|\(weekNumber ?? 0)|\(reloadCount)"
    }

    private func loadData() async {
        let requestedID = UUID()
        activeRequest = requestedID
        isLoading = true
        response = nil
        errorMessage = nil
        do {
            let res = try await service.fetchFreeAuditories(
                building: selectedBuilding.rawValue,
                day: selectedDay,
                slot: selectedSlot,
                week: weekNumber
            )
            guard !Task.isCancelled, activeRequest == requestedID else { return }
            displayedDate = res.date.map(Self.formatDate)
            response = res
        } catch {
            guard !Task.isCancelled, activeRequest == requestedID else { return }
            errorMessage = NSLocalizedString("rooms_unavailable", comment: "")
        }
        isLoading = false
    }

    private static func formatDate(_ value: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.calendar = minskCalendar
        parser.timeZone = minskCalendar.timeZone
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: value) else { return value }

        let formatter = DateFormatter()
        formatter.timeZone = minskCalendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("d MMMM")
        return formatter.string(from: date)
    }

    private static var minskCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Minsk") ?? .gmt
        return calendar
    }

    private static func currentDayName(at date: Date = Date()) -> String {
        let calendar = minskCalendar
        let weekday = calendar.component(.weekday, from: date)
        // 1 = Sun, 2 = Mon, 3 = Tue, 4 = Wed, 5 = Thu, 6 = Fri, 7 = Sat
        switch weekday {
        case 2: return "Понедельник"
        case 3: return "Вторник"
        case 4: return "Среда"
        case 5: return "Четверг"
        case 6: return "Пятница"
        case 7: return "Суббота"
        default: return "Воскресенье"
        }
    }
}

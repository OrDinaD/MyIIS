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
    @State private var displayedDate: String?

    private let service = FreeAuditoriesService.shared

    private static let daysOfWeek = [
        "Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота", "Воскресенье"
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                buildingPicker
                VStack(alignment: .leading, spacing: 8) {
                    slotAndDayBar
                    weekPicker
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                Divider()

                if isLoading && response == nil {
                    loadingView
                } else if let error = errorMessage, response == nil {
                    errorView(error)
                } else {
                    contentView
                }
            }
            .navigationTitle(NSLocalizedString("free_auditories_title", value: "Свободные аудитории", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(NSLocalizedString("common_close", value: "Закрыть", comment: "")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        reloadCount += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Обновить список аудиторий")
                    .disabled(isLoading)
                }
            }
            .searchable(
                text: $searchQuery,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: Text(NSLocalizedString("free_auditories_search_prompt", value: "Номер аудитории...", comment: ""))
            )
            .task(id: requestID) {
                await loadData()
            }
        }
    }

    // MARK: - Subviews

    private var buildingPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(BSUIRBuilding.allCases) { building in
                    Button {
                        selectedBuilding = building
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "building.2.fill")
                                .font(.caption2)
                            Text(building.displayName)
                                .font(.subheadline.weight(selectedBuilding == building ? .semibold : .regular))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            selectedBuilding == building
                                ? Color.purple
                                : Color(uiColor: .secondarySystemFill),
                            in: Capsule()
                        )
                        .foregroundStyle(selectedBuilding == building ? .white : .primary)
                    }
                    .accessibilityAddTraits(selectedBuilding == building ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(uiColor: .systemBackground))
    }

    private var slotAndDayBar: some View {
        HStack(spacing: 12) {
            Menu {
                Picker("Пара", selection: $selectedSlot) {
                    ForEach(LessonTimeSlot.allSlots) { slot in
                        Text("\(slot.title) (\(slot.timeIntervalString))").tag(slot.slot)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "clock.fill")
                        .foregroundStyle(.purple)
                        .font(.caption)
                    if let slot = LessonTimeSlot.allSlots.first(where: { $0.slot == selectedSlot }) {
                        Text("\(slot.title) (\(slot.timeIntervalString))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
            }

            Menu {
                Picker("День", selection: $selectedDay) {
                    ForEach(Self.daysOfWeek, id: \.self) { day in
                        Text(day).tag(day)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "calendar")
                        .foregroundStyle(.blue)
                        .font(.caption)
                    Text(selectedDay)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var weekPicker: some View {
        Menu {
            Picker("Учебная неделя", selection: $weekNumber) {
                Text("Текущая").tag(nil as Int?)
                ForEach(1 ... 4, id: \.self) { week in
                    Text("\(week) неделя").tag(Optional(week))
                }
            }
        } label: {
            Label {
                if let weekNumber {
                    Text("Учебная неделя: \(weekNumber)")
                } else {
                    Text("Текущая учебная неделя")
                }
            } icon: {
                Image(systemName: "calendar.badge.clock")
            }
            .font(.subheadline)
        }
    }

    private var contentView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let resp = response {
                    statusSummaryCard(resp)
                    auditoriesGrid(resp)
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func statusSummaryCard(_ resp: FreeAuditoriesResponse) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                    Text("Свободно: \(resp.freeAuditories.count)")
                        .font(.headline.weight(.semibold))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(resp.building) корпус • \(resp.day) • \(resp.timeSlot)")
                    if let displayedDate {
                        Text("\(displayedDate) • \(resp.weekNumber) учебная неделя")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(resp.totalAuditories)")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.purple)
                Text("всего ауд.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func auditoriesGrid(_ resp: FreeAuditoriesResponse) -> some View {
        let items = filteredAuditories(resp.freeAuditories)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Свободные кабинеты (\(items.count))")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "door.left.hand.closed")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(resp.freeAuditories.isEmpty
                         ? "На эту пару нет свободных аудиторий"
                         : "По этому номеру ничего не найдено")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                    ForEach(items, id: \.self) { aud in
                        auditoryBadge(name: aud)
                    }
                }
            }
        }
    }

    private func auditoryBadge(name: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
            Text(name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.green.opacity(0.3), lineWidth: 1)
        )
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .progressViewStyle(.circular)
            Text("Поиск свободных аудиторий...")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Повторить") {
                reloadCount += 1
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    // MARK: - Logic

    private func filteredAuditories(_ list: [String]) -> [String] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return list }
        return list.filter { $0.lowercased().contains(query) }
    }

    private var requestID: String {
        "\(selectedBuilding.rawValue)|\(selectedDay)|\(selectedSlot)|\(weekNumber ?? 0)|\(reloadCount)"
    }

    private func loadData() async {
        let requestedID = requestID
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
            guard !Task.isCancelled, requestID == requestedID else { return }
            displayedDate = res.date.map(Self.formatDate)
            response = res
        } catch {
            guard !Task.isCancelled, requestID == requestedID else { return }
            errorMessage = "Данные о занятости аудиторий пока недоступны."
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

import SwiftUI

enum ScheduleComparisonCopy {
    static func text(_ key: String) -> String {
        NSLocalizedString(key, tableName: "ScheduleComparison", comment: "")
    }
}

enum ScheduleSwipe {
    static func offset(for translation: CGSize, direction: LayoutDirection) -> Int? {
        guard abs(translation.width) >= 55,
              abs(translation.width) > abs(translation.height) * 1.5 else { return nil }
        let offset = translation.width < 0 ? 1 : -1
        return direction == .rightToLeft ? -offset : offset
    }
}

@MainActor
struct ScheduleComparisonView: View {
    let source: ScheduleServiceViewModel
    @State private var model: ScheduleComparisonViewModel
    @State private var pickerSide: Int?
    @State private var showsCalendar = false
    @State private var selectedLesson: DisciplineSchedule?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var showsWindowInfo = false
    @ScaledMetric(relativeTo: .subheadline) private var windowWidth = 96

    init(source: ScheduleServiceViewModel) {
        self.source = source
        let isGroup = source.mode == .group && source.dataSource == .api
        let comparison = ScheduleComparisonViewModel(
            group: isGroup ? (source.schedule?.group?.name ?? source.accountGroupName) : source.accountGroupName,
            schedule: isGroup ? source.schedule : nil,
            subgroup: isGroup ? source.subgroupFilter : .all
        )
        comparison.groups = source.groups
        _model = State(initialValue: comparison)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                dateNavigation
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .contentShape(Rectangle())
                    .simultaneousGesture(daySwipe)
                GeometryReader { geometry in
                    let width = dynamicTypeSize.isAccessibilitySize
                        ? max(geometry.size.width, 600) : geometry.size.width
                    let columnWidth = max(0, (width - 33) / 2)
                    ScrollView(dynamicTypeSize.isAccessibilitySize ? [.horizontal, .vertical] : [.vertical]) {
                        VStack(spacing: 12) {
                            HStack(spacing: 0) {
                                groupControl(0).frame(width: columnWidth)
                                Divider()
                                groupControl(1).frame(width: columnWidth)
                            }
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                            if !model.loading.contains(true), let windows = model.commonWindows[model.startDate] {
                                sharedTime(windows)
                            }
                            if model.loading.contains(true) || model.days[0].first?.date != model.startDate {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 32)
                            } else if model.rows.isEmpty {
                                HStack(alignment: .top, spacing: 12) {
                                    emptyDay(0)
                                    emptyDay(1)
                                }
                                .padding(.vertical, 32)
                            } else {
                                ForEach(model.rows) { row in
                                    ForEach(row.sharedLessons) { lesson in
                                        lessonButton(lesson, shared: true)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .background(
                                                Color(uiColor: .secondarySystemGroupedBackground),
                                                in: RoundedRectangle(cornerRadius: 14)
                                            )
                                    }
                                    if row.lessons.contains(where: { !$0.isEmpty }) {
                                        ScheduleComparisonGridRow {
                                            rowCell(row, side: 0).frame(width: columnWidth)
                                        } right: {
                                            rowCell(row, side: 1).frame(width: columnWidth)
                                        }
                                        .fixedSize(horizontal: false, vertical: true)
                                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                                        .clipShape(RoundedRectangle(cornerRadius: 14))
                                    }
                                }
                            }
                        }

                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                        .frame(width: width)
                    }
                    .id(model.startDate)
                    .contentShape(Rectangle())
                    .simultaneousGesture(daySwipe, including: dynamicTypeSize.isAccessibilitySize ? .none : .all)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(ScheduleComparisonCopy.text("title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("common_done", value: "Готово", comment: "")) { dismiss() }
                }
            }
            .sheet(item: $selectedLesson) { lesson in
                ScheduleLessonDetailSheet(
                    lesson: lesson,
                    onTeacherScheduleTap: { teacher in
                        selectedLesson = nil
                        dismiss()
                        Task { await source.openTeacherSchedule(teacher) }
                    },
                    onGroupTap: { group in
                        selectedLesson = nil
                        Task { await model.select(group, side: 1) }
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(28)
            }
            .sheet(isPresented: $showsCalendar) { calendarSheet }
            .sheet(isPresented: Binding(
                get: { pickerSide != nil },
                set: { if !$0 { pickerSide = nil } }
            )) {
                if let side = pickerSide {
                    ScheduleComparisonGroupPicker(source: source, model: model) { group in
                        pickerSide = nil
                        Task { await model.select(group.name, side: side) }
                    }
                }
            }
            .task {
                if model.schedules[0] == nil, !model.groupNames[0].isEmpty {
                    await model.load(0)
                } else {
                    await model.rebuild()
                }
            }
        }
    }

    private func sharedTime(_ windows: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(ScheduleComparisonCopy.text("common"))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    showsWindowInfo.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(ScheduleComparisonCopy.text("info"))
            }
            if windows.isEmpty {
                Text(ScheduleComparisonCopy.text("no_common")).font(.subheadline)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: windowWidth), spacing: 6, alignment: .leading)], spacing: 8) {
                    ForEach(windows, id: \.self) { window in
                        Text(window)
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if showsWindowInfo {
                Text(ScheduleComparisonCopy.text("availability_note"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.bottom, 14)
        .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }

    private var daySwipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard let offset = ScheduleSwipe.offset(for: value.translation, direction: layoutDirection) else {
                    return
                }
                shift(offset)
            }
    }

    private var dateNavigation: some View {
        HStack(spacing: 8) {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel(ScheduleComparisonCopy.text("previous_day"))
            .disabled(model.loading.contains(true) || model.previousDay == nil)
            Button { showsCalendar = true } label: {
                Text("\(model.startDate.formatted(.dateTime.day().month(.wide))) (\(model.startDate.formatted(.dateTime.weekday(.abbreviated)).capitalized))")
                    .font(.headline)
                    .accessibilityLabel(model.startDate.formatted(.dateTime.day().month(.wide).weekday(.wide)))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(ScheduleComparisonCopy.text("choose_date"))
            Button { shift(1) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .accessibilityLabel(ScheduleComparisonCopy.text("next_day"))
            .disabled(model.loading.contains(true) || model.nextDay == nil)
        }
    }

    private var calendarSheet: some View {
        NavigationStack {
            DatePicker(
                ScheduleComparisonCopy.text("date"), selection: Binding(get: { model.startDate }, set: { model.show($0) }),
                in: model.dateRange, displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .padding()
            .navigationTitle(ScheduleComparisonCopy.text("choose_date"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(ScheduleComparisonCopy.text("today")) {
                        model.show(Date())
                        showsCalendar = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("common_done", value: "Готово", comment: "")) { showsCalendar = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func shift(_ count: Int) {
        guard !model.loading.contains(true) else { return }
        model.show(count < 0 ? model.previousDay : model.nextDay)
    }

    private func groupControl(_ side: Int) -> some View {
        VStack(spacing: 4) {
            Menu {
                Button(ScheduleComparisonCopy.text("choose_group")) { pickerSide = side }
                if !source.pinnedGroupNames.isEmpty {
                    Divider()
                    ForEach(source.pinnedGroupNames, id: \.self) { group in
                        Button {
                            let subgroup = source.restoredSubgroupFilter(for: group)
                            Task { await model.select(group, side: side, subgroup: subgroup) }
                        } label: {
                            Text(source.pinnedGroupMenuTitle(for: group))
                            Text(source.restoredSubgroupFilter(for: group).localizedTitle)
                            Image(systemName: "pin")
                        }
                    }
                }
                Divider()
                Picker(ScheduleComparisonCopy.text("subgroup"), selection: Binding(
                    get: { model.subgroups[side] },
                    set: { value in
                        model.subgroups[side] = value
                        Task { await model.rebuild() }
                    }
                )) {
                    ForEach(model.subgroupOptions(side), id: \.self) { number in
                        Text(number == 0 ? ScheduleSubgroupFilter.all.localizedTitle
                             : ScheduleSubgroupFilter.subgroup(number).localizedTitle).tag(number)
                    }
                }
                .disabled(model.schedules[side] == nil)
            } label: {
                VStack(spacing: 5) {
                    HStack(spacing: 5) {
                        Text(model.groupNames[side].isEmpty ? ScheduleComparisonCopy.text("choose_group")
                             : source.pinnedGroupAlias(for: model.groupNames[side]) ?? model.groupNames[side])
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    if !model.groupNames[side].isEmpty {
                        let number = model.subgroups[side]
                        let filter: ScheduleSubgroupFilter = number == 0 ? .all : .subgroup(number)
                        let group = source.pinnedGroupAlias(for: model.groupNames[side]) == nil ? "" : model.groupNames[side] + " · "
                        Text(group + filter.localizedTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 62)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("comparisonGroup\(side)")
            if model.loading[side] {
                ProgressView().accessibilityLabel(NSLocalizedString("common_loading", comment: ""))
            } else if let error = model.errors[side] {
                Text(error).font(.caption).foregroundStyle(.secondary)
                Button(ScheduleComparisonCopy.text("retry")) {
                    Task { await model.load(side, force: true) }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func emptyDay(_ side: Int) -> some View {
        let day = model.days[side].first
        return Text(model.groupNames[side].isEmpty ? ScheduleComparisonCopy.text("choose_group")
                    : day?.unavailable != false ? ScheduleComparisonCopy.text("unavailable")
                    : ScheduleComparisonCopy.text("no_lessons"))
            .font(.subheadline).foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private func lessonButton(_ lesson: DisciplineSchedule, shared: Bool = false) -> some View {
        Button { selectedLesson = lesson } label: {
            ScheduleComparisonLessonCell(lesson: lesson, isShared: shared)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(NSLocalizedString("schedule_card_details_hint", comment: ""))
    }

    private func rowCell(_ row: ScheduleComparisonRow, side: Int) -> some View {
        VStack(spacing: 8) {
            if row.lessons[side].isEmpty {
                ScheduleComparisonGapCell(
                    start: row.startTime, end: row.endTime,
                    title: model.groupNames[side].isEmpty ? ScheduleComparisonCopy.text("choose_group")
                        : model.days[side].first?.unavailable != false ? ScheduleComparisonCopy.text("unavailable")
                        : NSLocalizedString("comparison_free", comment: "")
                )
            } else {
                ForEach(row.lessons[side]) { lesson in
                    if lesson.id != row.lessons[side].first?.id { Divider() }
                    lessonButton(lesson)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ScheduleComparisonGridRow<Left: View, Right: View>: View {
    @ViewBuilder let left: () -> Left
    @ViewBuilder let right: () -> Right

    var body: some View {
        HStack(spacing: 0) {
            left().frame(maxWidth: .infinity)
            Divider()
            right().frame(maxWidth: .infinity)
        }
    }
}

private struct ScheduleComparisonLessonCell: View {
    let lesson: DisciplineSchedule
    var isShared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(lesson.startLessonTime)–\(lesson.endLessonTime)")
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Text(lesson.subject + (lesson.subgroup > 0 ? " (\(lesson.subgroup))" : ""))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let teacher = lesson.employees.first {
                    TeacherAvatarView(teacher: teacher, size: isShared ? 36 : 26)
                }
            }
            if !lesson.lessonTypeAbbrev.isEmpty {
                HStack(spacing: 6) {
                    Circle()
                        .fill(ScheduleColorPreferences.color(for: lesson.lessonTypeAbbrev))
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(lesson.lessonTypeAbbrev)
                        .font(.caption.weight(.medium))
                }
            }
            if !lesson.location.isEmpty {
                Text(lesson.location)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue(lesson.employees.map(\.fullName).joined(separator: ", "))
    }
}

private struct ScheduleComparisonGapCell: View {
    let start: String
    let end: String
    var title = NSLocalizedString("comparison_free", comment: "")

    var body: some View {
        Text(title)
            .font(.subheadline)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.secondary.opacity(0.05))
            .accessibilityValue("\(start)–\(end)")
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private struct ScheduleComparisonGroupPicker: View {
    let source: ScheduleServiceViewModel
    let model: ScheduleComparisonViewModel
    let onSelect: (StudyGroup) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private var groups: [StudyGroup] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.groups.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
            || $0.scheduleSearchDetails.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if model.groups.isEmpty {
                    if model.isDirectoryLoading {
                        ProgressView()
                    } else {
                        Text(model.directoryError ?? ScheduleComparisonCopy.text("directory_empty"))
                        Button(ScheduleComparisonCopy.text("retry")) {
                            Task { await model.loadDirectory(force: true) }
                        }
                    }
                }
                if !model.groups.isEmpty, groups.isEmpty {
                    Text(ScheduleComparisonCopy.text("no_results"))
                }
                ForEach(groups, id: \.name) { group in
                    ScheduleGroupSearchRow(
                        group: group, alias: source.pinnedGroupAlias(for: group.name),
                        isAccountGroup: group.name == source.accountGroupName,
                        isPinned: source.isGroupPinned(group.name),
                        onSelect: { onSelect(group) }
                    )
                }
            }
            .searchable(text: $query, prompt: ScheduleComparisonCopy.text("search"))
            .navigationTitle(ScheduleComparisonCopy.text("choose_group"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common_cancel", value: "Отмена", comment: "")) { dismiss() }
                }
            }
            .task { await model.loadDirectory() }
        }
    }
}

#Preview("Comparison cards") {
    let lesson = DisciplineSchedule(
        id: "comparison-preview", auditories: ["601б-5 к."], endLessonTime: "18:30",
        lessonTypeAbbrev: "ПЗ", note: nil, subgroup: 2, startLessonTime: "17:05",
        studentGroups: [], subject: "СтатМОД", subjectFullName: nil, weekNumbers: [],
        employees: [
            DisciplineEmployee(
                id: -1, firstName: "Анна", middleName: "Ивановна", lastName: "Пример",
                photoLink: nil, degree: nil, degreeAbbrev: nil, rank: nil, email: nil,
                urlId: nil, calendarId: nil, jobPositions: nil, isChief: nil
            )
        ], lessonDate: nil, startLessonDate: nil, endLessonDate: nil,
        isAnnouncement: false, isSplit: false
    )
    VStack(spacing: 16) {
        HStack {
            Image(systemName: "chevron.left").frame(width: 44, height: 44)
            Text("5 октября (Пн)").font(.headline).frame(maxWidth: .infinity)
            Image(systemName: "chevron.right").frame(width: 44, height: 44)
        }
        VStack(spacing: 0) {
            ScheduleComparisonGridRow {
                Text("420603 (2)").font(.subheadline.weight(.semibold))
            } right: {
                Text("420604 (1)").font(.subheadline.weight(.semibold))
            }.frame(height: 52)
            Divider()
            ScheduleComparisonGridRow {
                ScheduleComparisonLessonCell(lesson: lesson)
            } right: {
                ScheduleComparisonGapCell(start: "17:05", end: "18:30")
            }.fixedSize(horizontal: false, vertical: true)
            Divider()
            ScheduleComparisonGridRow {
                ScheduleComparisonLessonCell(lesson: lesson)
            } right: {
                ScheduleComparisonLessonCell(lesson: lesson)
            }.fixedSize(horizontal: false, vertical: true)
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
        }
        ScheduleComparisonLessonCell(lesson: lesson, isShared: true)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        Spacer()
    }
    .padding(16)
    .background(Color(uiColor: .systemGroupedBackground))
}

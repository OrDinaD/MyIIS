import SwiftUI

/// Search controls own their presentation state and share the schedule model.
struct ScheduleSearchSheet: View {
    @Bindable var viewModel: ScheduleServiceViewModel
    @Binding var isPresented: Bool
    var onSelectGroup: ((StudyGroup) -> Void)?
    var onSelectTeacher: ((ScheduleEmployeeDirectoryEntry) -> Void)?
    @State private var scope = ScheduleLookupMode.teacher
    @State private var query = ""
    @State private var results = ScheduleDirectoryResults()
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var showsNumberFinder = false
    @State private var renamingPinnedGroupName: String?
    @State private var pinnedGroupAliasDraft = ""

    private var isGroupAliasEditorPresented: Binding<Bool> {
        Binding(
            get: { renamingPinnedGroupName != nil },
            set: { isPresented in
                if !isPresented {
                    renamingPinnedGroupName = nil
                }
            }
        )
    }

    private func beginRenamingPinnedGroup(_ groupName: String) {
        pinnedGroupAliasDraft = viewModel.pinnedGroupAlias(for: groupName) ?? ""
        renamingPinnedGroupName = groupName
    }

    var body: some View {
        List {
            if query.nilIfBlank == nil {
                Picker(NSLocalizedString("services_schedule_search_title", comment: ""), selection: $scope) {
                    ForEach(ScheduleLookupMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                if scope == .group {
                    Button {
                        showsNumberFinder = true
                    } label: {
                        Label(ScheduleSearchCopy.text("number_finder"), systemImage: "number")
                    }
                    .accessibilityIdentifier("schedule.numberFinder.open")
                }
            }

            if loading {
                ProgressView(ScheduleSearchCopy.text("loading_directory"))
                    .listRowBackground(Color.clear)
            } else if let errorMessage {
                Section {
                    Text(errorMessage).foregroundStyle(.secondary)
                    Button(ScheduleSearchCopy.text("retry")) { Task { await load(force: true) } }
                }
            }
            if query.nilIfBlank != nil {
                if results.teachers.isEmpty, results.groups.isEmpty, !loading, errorMessage == nil {
                    ContentUnavailableView.search(text: query)
                        .listRowBackground(Color.clear)
                }
                if query.first?.isNumber == true {
                    groupSection("schedule_all_groups_header", results.groups)
                }
                teacherSection("directory_teachers", results.teachers)
                if query.first?.isNumber != true {
                    groupSection("schedule_all_groups_header", results.groups)
                }
            } else if scope == .teacher {
                if !loading, errorMessage == nil, viewModel.employees.isEmpty {
                    ServiceEmptyState(text: NSLocalizedString("services_schedule_employees_empty", comment: ""))
                }
                teacherSection("schedule_pinned_header", results.pinnedTeachers)
                teacherSection("schedule_recents_header", results.recentTeachers)
                teacherSection("directory_teachers", results.teachers)
            } else {
                if !loading, errorMessage == nil, viewModel.groups.isEmpty {
                    ServiceEmptyState(text: NSLocalizedString("services_schedule_groups_empty", comment: ""))
                }
                groupSection("schedule_pinned_header", results.pinnedGroups)
                groupSection("schedule_recents_header", results.recentGroups)
                groupSection("schedule_all_groups_header", results.groups)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(NSLocalizedString("services_schedule_search_title", comment: ""))
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: Text(NSLocalizedString("directory_prompt", comment: ""))
        )
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await load(force: true) }
        .fullScreenCover(isPresented: $showsNumberFinder) {
            ScheduleGroupNumberFinder(viewModel: viewModel, onSelect: selectGroup)
        }
        .task { await load(force: false) }
        .onChange(of: viewModel.employees) { updateResults() }
        .onChange(of: viewModel.groups) { updateResults() }
        .task(id: query) {
            if query.nilIfBlank != nil {
                try? await Task.sleep(for: .milliseconds(150))
            }
            guard !Task.isCancelled else { return }
            updateResults()
        }
        .onChange(of: viewModel.pinnedGroupNames) { updateResults() }
        .onChange(of: viewModel.pinnedTeachers) { updateResults() }
        .onChange(of: viewModel.recentTeachers) { updateResults() }
        .onChange(of: viewModel.recentGroupNames) { updateResults() }
        .alert(
            NSLocalizedString("schedule_group_alias_title", value: "Название группы", comment: ""),
            isPresented: isGroupAliasEditorPresented
        ) {
            TextField(
                NSLocalizedString("schedule_group_alias_placeholder", value: "Например, Илюха-3", comment: ""),
                text: $pinnedGroupAliasDraft
            )
            Button(NSLocalizedString("common_cancel", comment: ""), role: .cancel) {
                renamingPinnedGroupName = nil
            }
            if let group = renamingPinnedGroupName, viewModel.pinnedGroupAlias(for: group) != nil {
                Button(
                    NSLocalizedString("schedule_group_alias_remove", value: "Удалить название", comment: ""),
                    role: .destructive
                ) {
                    viewModel.setPinnedGroupAlias(nil, for: group)
                    renamingPinnedGroupName = nil
                }
            }
            Button(NSLocalizedString("common_save", comment: "")) {
                guard let group = renamingPinnedGroupName else { return }
                viewModel.setPinnedGroupAlias(pinnedGroupAliasDraft, for: group)
                renamingPinnedGroupName = nil
            }
        } message: {
            if let group = renamingPinnedGroupName {
                Text(
                    String(
                        format: NSLocalizedString("schedule_group_alias_group_format", value: "Группа %@", comment: ""),
                        group
                    )
                )
            }
        }
    }

    @ViewBuilder
    private func teacherSection(_ key: String, _ teachers: [ScheduleEmployeeDirectoryEntry]) -> some View {
        if !teachers.isEmpty {
            Section(NSLocalizedString(key, comment: "")) {
                ForEach(teachers) { employee in
                    ScheduleTeacherRow(
                        employee: employee,
                        isPinned: viewModel.isTeacherPinned(employee.urlId ?? ""),
                        onSelect: selectTeacher,
                        onTogglePin: viewModel.togglePinnedTeacher
                    )
                    .listRowInsets(EdgeInsets())
                }
            }
        }
    }

    @ViewBuilder
    private func groupSection(_ key: String, _ groups: [StudyGroup]) -> some View {
        if !groups.isEmpty {
            Section(NSLocalizedString(key, comment: "")) {
                ForEach(groups, id: \.name) { group in
                    ScheduleGroupSearchRow(
                        group: group,
                        alias: viewModel.pinnedGroupAlias(for: group.name),
                        isAccountGroup: viewModel.accountGroupName == group.name,
                        isPinned: viewModel.isGroupPinned(group.name),
                        onSelect: { selectGroup(group) },
                        onTogglePin: { viewModel.togglePinnedGroup(group) },
                        onRename: { beginRenamingPinnedGroup(group.name) }
                    )
                    .listRowInsets(EdgeInsets())
                }
            }
        }
    }

    private func selectGroup(_ group: StudyGroup) {
        isPresented = false
        if let onSelectGroup {
            onSelectGroup(group)
        } else {
            viewModel.hasLoadedInitialData = true
            viewModel.prepareForAPISource()
            viewModel.dataSource = .api
            Task { await viewModel.loadGroup(group.name) }
        }
    }

    private func selectTeacher(_ teacher: ScheduleEmployeeDirectoryEntry) {
        isPresented = false
        if let onSelectTeacher {
            onSelectTeacher(teacher)
        } else {
            viewModel.hasLoadedInitialData = true
            viewModel.prepareForAPISource()
            viewModel.dataSource = .api
            Task { await viewModel.loadEmployee(teacher) }
        }
    }

    private func updateResults() {
        results = viewModel.directoryResults(query: query)
    }

    private func load(force: Bool) async {
        loading = true
        errorMessage = nil
        updateResults()
        async let teachers = viewModel.loadCatalogTeachers(force: force)
        async let groups = viewModel.loadCatalogGroups(force: force)
        let errors = await [teachers, groups]
        guard !Task.isCancelled else { return }
        errorMessage = errors.compactMap { $0 }.first
        loading = false
        updateResults()
    }
}

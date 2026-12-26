import Foundation

extension ScheduleServiceViewModel {
    func scheduleDebouncedSearchUpdate() {
        searchDebounceTask?.cancel()
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            debouncedQuery = value
        }
    }

    func loadDirectoryIfNeeded(force: Bool) async {
        let shouldLoadGroups = mode == .group && (groups.isEmpty || force)
        let shouldLoadEmployees = mode == .teacher && (employees.isEmpty || force)
        guard shouldLoadGroups || shouldLoadEmployees else {
            hasLoadedInitialData = true
            return
        }

        guard !isDirectoryLoading else { return }

        if shouldLoadGroups, let cachedGroups = api.cachedStudentGroups() {
            groups = cachedGroups.sorted { $0.name < $1.name }
        }
        if shouldLoadEmployees, let cachedEmployees = api.cachedEmployees() {
            employees = Self.filteredEmployeeDirectory(cachedEmployees)
        }

        let requestedMode = mode
        isDirectoryLoading = true
        updateLoadingState()
        defer {
            isDirectoryLoading = false
            updateLoadingState()
            hasLoadedInitialData = true
            if mode != requestedMode {
                Task { await loadDirectoryIfNeeded(force: false) }
            }
        }

        do {
            if shouldLoadGroups {
                groups = try await api.fetchAllStudentGroups(preferCachedResponse: !force)
                    .sorted { $0.name < $1.name }
            }
            if shouldLoadEmployees {
                employees = Self.filteredEmployeeDirectory(
                    try await api.fetchAllEmployees(preferCachedResponse: !force)
                )
            }
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            errorMessage = userFacingScheduleError(error)
        }
    }

    func updateLoadingState() {
        isLoading = isDirectoryLoading || activeScheduleRequestID != nil
    }

    static func filteredEmployeeDirectory(
        _ entries: [ScheduleEmployeeDirectoryEntry]
    ) -> [ScheduleEmployeeDirectoryEntry] {
        entries
            .filter { ($0.urlId?.isEmpty == false) }
            .sorted { $0.directoryName.localizedCaseInsensitiveCompare($1.directoryName) == .orderedAscending }
    }
}

struct ScheduleDirectoryResults {
    var teachers: [ScheduleEmployeeDirectoryEntry] = []
    var groups: [StudyGroup] = []
    var pinnedTeachers: [ScheduleEmployeeDirectoryEntry] = []
    var recentTeachers: [ScheduleEmployeeDirectoryEntry] = []
    var pinnedGroups: [StudyGroup] = []
    var recentGroups: [StudyGroup] = []
}

extension ScheduleServiceViewModel {
    func loadCatalogTeachers(force: Bool) async -> String? {
        guard employees.isEmpty || force else { return nil }
        do {
            let entries = try await api.fetchAllEmployees(preferCachedResponse: !force)
            guard !Task.isCancelled else { return nil }
            employees = Self.filteredEmployeeDirectory(entries)
            return nil
        } catch {
            return userFacingScheduleError(error)
        }
    }

    func loadCatalogGroups(force: Bool) async -> String? {
        guard groups.isEmpty || force else { return nil }
        do {
            let entries = try await api.fetchAllStudentGroups(preferCachedResponse: !force)
            guard !Task.isCancelled else { return nil }
            groups = entries.sorted { $0.name < $1.name }
            return nil
        } catch {
            return userFacingScheduleError(error)
        }
    }

    func directoryResults(query: String) -> ScheduleDirectoryResults {
        if let needle = query.nilIfBlank {
            return ScheduleDirectoryResults(
                teachers: matchingEmployees(for: needle, limit: employees.count),
                groups: matchingGroups(for: needle)
            )
        }
        let teacherLookup = Dictionary(employees.compactMap { employee in
            employee.urlId.map { ($0, employee) }
        }, uniquingKeysWith: { first, _ in first })
        let groupLookup = Dictionary(groups.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let pinned = Set(pinnedTeachers.map(\.urlId))
        let pinnedNames = Set(pinnedGroupNames)
        let priority = pinned.union(recentTeachers.map(\.urlId))
        let priorityNames = pinnedNames.union(recentGroupNames)
        return ScheduleDirectoryResults(
            teachers: employees.filter { !priority.contains($0.urlId ?? "") },
            groups: groups.filter { !priorityNames.contains($0.name) },
            pinnedTeachers: pinnedTeachers.compactMap { teacherLookup[$0.urlId] },
            recentTeachers: recentTeachers.filter { !pinned.contains($0.urlId) }.compactMap { teacherLookup[$0.urlId] },
            pinnedGroups: pinnedGroupNames.compactMap { groupLookup[$0] },
            recentGroups: recentGroupNames.filter { !pinnedNames.contains($0) }.compactMap { groupLookup[$0] }
        )
    }
}

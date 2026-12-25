import SwiftUI

struct AttendanceView: View {
    var usesOwnNavigation = true
    @EnvironmentObject private var authService: AuthenticationService
    @State private var viewModel = AttendanceViewModel()
    @State private var showLoginSheet = false
    private let router = AppRouter.shared

    var body: some View {
        Group {
            if usesOwnNavigation {
                NavigationStack { content }
            } else {
                content
            }
        }
        .appBackground()
    }

    private var content: some View {
        ScrollView {
            attendanceContent
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
        }
        .navigationTitle(NSLocalizedString("attendance_title", comment: ""))
        .navigationBarTitleDisplayMode(.large)
        .hiddenNavigationBarBackground()
        .task {
            viewModel.configurePeriod(course: authService.currentUser?.education.course)
            if router.takeNotificationDestination(for: .attendance) != nil {
                await viewModel.reload()
            } else {
                await viewModel.loadDataIfNeeded()
            }
        }
        .onChange(of: router.pendingNotificationDestination) { _, destination in
            guard destination == .attendance,
                  router.takeNotificationDestination(for: .attendance) != nil else { return }
            reloadIfNeeded()
        }
        .refreshable { await viewModel.reload() }
        .sheet(isPresented: $showLoginSheet) {
            LoginView()
        }
    }

    @ViewBuilder
    private var attendanceContent: some View {
        if viewModel.isUnauthorized && !viewModel.hasVisibleData {
            unauthorizedView
                .padding(.top, 40)
        } else {
            VStack(spacing: 20) {
                if viewModel.isUnauthorized {
                    AttendanceInlineErrorBanner(message: NSLocalizedString("api_error_session_expired", comment: "")) {
                        showLoginSheet = true
                    }
                } else if viewModel.isShowingStaleDataWarning {
                    StaleDataBanner(lastUpdateTime: viewModel.lastUpdateTime, errorMessage: viewModel.errorMessage) {
                        await viewModel.reload()
                    }
                } else if let message = viewModel.errorMessage {
                    AttendanceInlineErrorBanner(message: message) {
                        Task { await viewModel.reload() }
                    }
                }

                CertificatesSection(
                    certificates: viewModel.certificates,
                    groupedCertificates: viewModel.groupedCertificates,
                    faculty: viewModel.faculty,
                    isLoading: viewModel.isLoading,
                    errorMessage: viewModel.sectionErrors[.certificates],
                    onRetry: reloadIfNeeded
                )

                AllPeriodOmissionsSection(
                    semesters: viewModel.selectedSemesters,
                    periodTerms: viewModel.periodTerms,
                    selection: Binding(get: { viewModel.selectedTerm }, set: { viewModel.selectPeriod($0) }),
                    hours: viewModel.selectedHours,
                    isLoading: viewModel.isLoading,
                    errorMessage: viewModel.sectionErrors[.allPeriod],
                    onRetry: reloadIfNeeded
                )

                AttendanceApplicationsSection(
                    applications: viewModel.applications,
                    isLoading: viewModel.isLoading,
                    errorMessage: viewModel.sectionErrors[.applications],
                    onRetry: reloadIfNeeded
                )
            }
        }
    }

    @ViewBuilder
    private var unauthorizedView: some View {
        ContentUnavailableView {
            Label(NSLocalizedString("api_error_session_expired", comment: ""), systemImage: "person.crop.circle.badge.exclamationmark")
        } description: {
            Text(NSLocalizedString("rating_auth_description", comment: ""))
        } actions: {
            Button(NSLocalizedString("login_button", comment: "")) {
                showLoginSheet = true
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func reloadIfNeeded() {
        Task { await viewModel.reload() }
    }
}

private struct AllPeriodOmissionsSection: View {
    let semesters: [AttendanceSemester]
    let periodTerms: [Int]
    @Binding var selection: Int
    let hours: Int
    let isLoading: Bool
    let errorMessage: String?
    let onRetry: () -> Void

    var body: some View {
        AttendanceCard(
            title: NSLocalizedString("attendance_period_section_title", comment: ""),
            subtitle: NSLocalizedString("attendance_all_period_subtitle", comment: ""),
            icon: "calendar"
        ) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    periodMenu
                    Spacer(minLength: 0)
                    totalHours
                }
                VStack(alignment: .leading, spacing: 8) {
                    periodMenu
                    totalHours
                }
            }

            if isLoading && semesters.isEmpty {
                AttendanceLoadingBlockView()
            } else if let errorMessage {
                AttendanceSectionErrorView(message: errorMessage, action: onRetry)
            } else if semesters.isEmpty {
                Text(NSLocalizedString("attendance_all_period_empty", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 16) {
                    ForEach(semesters) { semester in
                        VStack(alignment: .leading, spacing: 8) {
                            if selection == 0 {
                                Text(String(format: NSLocalizedString("attendance_term_format", comment: ""), semester.id))
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            LazyVStack(spacing: 0) {
                                ForEach(semester.records) { record in
                                    if record.id != semester.records.first?.id {
                                        Divider().padding(.leading, 12)
                                    }
                                    omissionRow(record.omission)
                                }
                            }
                            .background(
                                Color(uiColor: .secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                    }
                }
            }
        }
    }

    private var periodTitle: String {
        selection == 0
            ? NSLocalizedString("attendance_all_period_title", comment: "")
            : String(format: NSLocalizedString("attendance_term_format", comment: ""), selection)
    }

    private var periodMenu: some View {
        Menu {
            Picker(NSLocalizedString("attendance_period_label", comment: ""), selection: $selection) {
                ForEach(periodTerms, id: \.self) { term in
                    Text(String(format: NSLocalizedString("attendance_term_format", comment: ""), term))
                        .tag(term)
                }
                Text(NSLocalizedString("attendance_all_period_title", comment: "")).tag(0)
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Text(periodTitle)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .menuOrder(.fixed)
        .accessibilityLabel(NSLocalizedString("attendance_period_label", comment: ""))
        .accessibilityValue(periodTitle)
        .accessibilityIdentifier("attendancePeriodPicker")
    }

    @ViewBuilder
    private var totalHours: some View {
        if errorMessage == nil && !(isLoading && semesters.isEmpty) {
            Text("\(hours) \(NSLocalizedString("attendance_hours_unit", comment: ""))")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func omissionRow(_ omission: DisrespectfulOmission) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(omission.subject.name)
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(omission.date) · \(omission.lessonTypeAbbrev)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text("\(omission.hours) \(NSLocalizedString("attendance_hours_unit", comment: ""))")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(12)
        .accessibilityElement(children: .combine)
    }
}

private struct CertificatesSection: View {
    @State private var selectedTerm: String?
    @State private var showsAll = false
    let certificates: [OmissionCertificate]
    let groupedCertificates: [(String, [OmissionCertificate])]
    let faculty: String?
    let isLoading: Bool
    let errorMessage: String?
    let onRetry: () -> Void

    var body: some View {
        AttendanceSectionContainer(
            title: NSLocalizedString("attendance_section_certificates", comment: ""),
            subtitle: NSLocalizedString("attendance_section_certificates_subtitle", comment: ""),
            icon: "cross.case.fill",
            isLoading: isLoading,
            errorMessage: errorMessage,
            isEmpty: certificates.isEmpty,
            onRetry: onRetry
        ) {
            AttendanceEmptyStateView(message: NSLocalizedString("attendance_no_certificates", comment: ""), action: onRetry)
        } content: {
            VStack(spacing: 12) {
                if let faculty, faculty != "ФИТУ" {
                    AttendanceInfoBanner(text: NSLocalizedString("attendance_info_banner", comment: ""))
                }

                HStack {
                    Picker("Семестр", selection: Binding(
                        get: { selectedTerm ?? terms.first ?? "" },
                        set: { selectedTerm = $0; showsAll = false }
                    )) {
                        ForEach(terms, id: \.self) { term in
                            Text(termTitle(term)).tag(term)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(showsAll ? .secondary : .accentColor)
                    Spacer()
                    Button("Все") { showsAll = true }
                        .buttonStyle(.bordered)
                        .frame(minWidth: 44, minHeight: 44)
                        .tint(showsAll ? .accentColor : .secondary)
                        .accessibilityAddTraits(showsAll ? .isSelected : [])
                }
                .frame(minHeight: 44)

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(visibleTerms, id: \.self) { term in
                        VStack(alignment: .leading, spacing: 10) {
                            if showsAll {
                                Text(termTitle(term))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            ForEach(items(for: term)) { certificate in
                                AttendanceCertificateRow(certificate: certificate)
                            }
                        }
                    }
                }
            }
        }
    }

    private var terms: [String] {
        groupedCertificates.map(\.0).sorted { (Int($0) ?? 0) > (Int($1) ?? 0) }
    }

    private var visibleTerms: [String] {
        if showsAll { return terms }
        let selected = selectedTerm.flatMap { terms.contains($0) ? $0 : nil } ?? terms.first
        return selected.map { [$0] } ?? []
    }

    private func items(for term: String) -> [OmissionCertificate] {
        (groupedCertificates.first { $0.0 == term }?.1 ?? [])
            .sorted { $0.dateFrom > $1.dateFrom }
    }

    private func termTitle(_ term: String) -> String {
        String(format: NSLocalizedString("attendance_term_format", comment: ""), Int(term) ?? 0)
    }
}

#Preview("Период и справки") {
    let payload = """
    [{"id":1,"dateFrom":1788220800000,"dateTo":1788566400000,"name":"Справка","term":5}]
    """
    let certificates = (try? JSONDecoder().decode([OmissionCertificate].self, from: Data(payload.utf8))) ?? []
    ScrollView {
        VStack(spacing: 20) {
            AllPeriodOmissionsSection(
                semesters: [], periodTerms: [5, 4, 3, 2, 1],
                selection: .constant(5), hours: 0, isLoading: false,
                errorMessage: nil, onRetry: {}
            )
            CertificatesSection(
                certificates: certificates, groupedCertificates: [("5", certificates), ("4", certificates)],
                faculty: nil, isLoading: false, errorMessage: nil, onRetry: {}
            )
        }
        .padding(16)
    }
    .background(Color(uiColor: .systemGroupedBackground))
}

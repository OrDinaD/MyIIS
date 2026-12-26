import SwiftUI

struct GradebookView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: GradebookViewModel
    @State private var expandedSubjectIDs: Set<MarkbookMark.ID> = []
    @State private var sharePayload: GradebookShareImagePayload?
    @State private var shareErrorMessage: String?
    @State private var isPreparingShareImage = false

    @MainActor
    init() {
        _viewModel = State(initialValue: GradebookViewModel())
    }

    @MainActor
    init(viewModel: GradebookViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    private var isCurrentSemesterSelected: Bool {
        guard let currentCourse = viewModel.currentCourse,
              let selected = viewModel.selectedSemesterKey else {
            return false
        }
        return selected == String(currentCourse)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerSection
                if viewModel.isShowingStaleDataWarning {
                    StaleDataBanner(lastUpdateTime: viewModel.lastUpdateTime, errorMessage: viewModel.errorMessage) {
                        await viewModel.refresh()
                    }
                }
                semesterSection
                marksSection
            }
            .frame(maxWidth: 720)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(NSLocalizedString("gradebook_title", comment: ""))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: prepareShareImage) {
                    if isPreparingShareImage {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label(NSLocalizedString("gradebook_share", comment: ""), systemImage: "square.and.arrow.up")
                    }
                }
                .disabled(viewModel.marksForSelectedSemester.isEmpty || isPreparingShareImage)
                .accessibilityLabel(NSLocalizedString("gradebook_share", comment: ""))
            }
        }
        .hiddenNavigationBarBackground()
        .sheet(item: $sharePayload) { payload in
            GradebookSharePreviewView(payload: payload)
        }
        .alert(NSLocalizedString("common_error", comment: ""), isPresented: shareErrorBinding) {
            Button(NSLocalizedString("common_ok", comment: "")) {
                shareErrorMessage = nil
            }
        } message: {
            Text(shareErrorMessage ?? "")
        }
        .task {
            await viewModel.loadIfNeeded()
        }
        .refreshable {
            await viewModel.refresh()
        }
        .onChange(of: viewModel.selectedSemesterKey) { _, _ in
            expandedSubjectIDs.removeAll()
        }
        .sensoryFeedback(.selection, trigger: viewModel.selectedSemesterKey)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.65), trigger: expandedSubjectIDs)
        .sensoryFeedback(.success, trigger: sharePayload != nil)
        .sensoryFeedback(.error, trigger: shareErrorMessage != nil)
    }

    private var shareErrorBinding: Binding<Bool> {
        Binding(
            get: { shareErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    shareErrorMessage = nil
                }
            }
        )
    }

    private func prepareShareImage() {
        guard let snapshot = makeShareSnapshot() else {
            shareErrorMessage = NSLocalizedString("gradebook_share_no_data", comment: "")
            return
        }

        isPreparingShareImage = true

        Task {
            defer { isPreparingShareImage = false }

            do {
                sharePayload = try await GradebookShareImageExporter.renderPNG(snapshot: snapshot)
            } catch {
                shareErrorMessage = error.localizedDescription
            }
        }
    }

    private func makeShareSnapshot() -> GradebookShareSnapshot? {
        guard let selectedSemesterKey = viewModel.selectedSemesterKey,
              !viewModel.marksForSelectedSemester.isEmpty
        else {
            return nil
        }

        return GradebookShareSnapshot(
            number: viewModel.numberText,
            semesterKey: selectedSemesterKey,
            semesterAverageText: viewModel.semesterAverageText,
            overallAverageText: viewModel.overallAverageText,
            generatedAt: Date(),
            subjects: viewModel.marksForSelectedSemester.map(makeShareSubject)
        )
    }

    private func makeShareSubject(from mark: MarkbookMark) -> GradebookShareSubject {
        let averageText = mark.averageForLastFourYearsText ?? "—"
        return GradebookShareSubject(
            id: mark.id,
            abbreviation: mark.subject.nonEmptyOrDash,
            fullName: mark.fullSubject.nonEmptyOrDash,
            controlForm: mark.formOfControl.nonEmptyOrDash,
            grade: mark.displayGrade.nonEmptyOrDash,
            averageText: averageText,
            retakesText: mark.displayRetakes.nonEmptyOrDash
        )
    }

    private var headerSection: some View {
        VStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    gradebookNumberMetric
                    Divider()
                    overallAverageMetric
                }
                .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 12) {
                    gradebookNumberMetric
                    Divider()
                    overallAverageMetric
                }
            }
            if viewModel.isLoading {
                ProgressView(NSLocalizedString("gradebook_loading", comment: ""))
                    .font(.footnote)
            }
            if let error = viewModel.errorMessage, viewModel.markbook == nil {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .gradebookPanel()
    }

    private var gradebookNumberMetric: some View {
        GradebookMetricCard(
            title: NSLocalizedString("gradebook_number_label", comment: ""),
            value: viewModel.numberText,
            systemImage: "number"
        )
        .textSelection(.enabled)
    }

    private var overallAverageMetric: some View {
        GradebookMetricCard(
            title: NSLocalizedString("gradebook_overall_average_label", comment: ""),
            value: viewModel.overallAverageText,
            systemImage: "chart.line.uptrend.xyaxis",
            tint: .accentColor
        )
    }

    private var semesterSection: some View {
        GradebookSection(title: NSLocalizedString("gradebook_section_semester", comment: "")) {
            if viewModel.semesterKeys.isEmpty {
                Text(NSLocalizedString("gradebook_semesters_not_found", comment: ""))
                    .foregroundStyle(.secondary)
            } else {
                semesterPicker
                    .padding(.bottom, 8)
                LabeledContent(NSLocalizedString("gradebook_semester_average", comment: ""), value: viewModel.semesterAverageText)
                if let yearlyAverage = viewModel.yearlyAverage {
                    Divider()
                        .padding(.vertical, 12)
                    LabeledContent {
                        Text(viewModel.yearlyAverageText)
                            .foregroundStyle(yearlyAverage > 8.75 ? .green : .yellow)
                            .fontWeight(.medium)
                    } label: {
                        Text(NSLocalizedString("gradebook_year_average", comment: ""))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var semesterPicker: some View {
        Picker(NSLocalizedString("gradebook_section_semester", comment: ""), selection: Binding(
            get: { viewModel.selectedSemesterKey ?? viewModel.semesterKeys.last ?? "" },
            set: { viewModel.selectSemester($0) }
        )) {
            ForEach(viewModel.semesterKeys, id: \.self) { key in
                Text(key).tag(key)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    @ViewBuilder
    private var marksSection: some View {
        let groups = viewModel.markGroups
        if groups.isEmpty {
            GradebookSection(title: NSLocalizedString("gradebook_section_subjects", comment: "")) {
                Text(NSLocalizedString("gradebook_no_subjects", comment: ""))
                    .foregroundStyle(.secondary)
            }
        }
        ForEach(groups) { group in
            GradebookSection(title: group.id, count: group.marks.count) {
                ForEach(group.marks) { mark in
                    if mark.id != group.marks.first?.id {
                        Divider()
                    }
                    MarkRow(mark: mark, isExpanded: expandedSubjectIDs.contains(mark.id), isCurrentSemester: isCurrentSemesterSelected) {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.23)) {
                            if !expandedSubjectIDs.insert(mark.id).inserted {
                                expandedSubjectIDs.remove(mark.id)
                            }
                        }
                    }
                }
            }
        }
    }
}

private extension View {
    func gradebookPanel(verticalPadding: CGFloat = 16) -> some View {
        frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, verticalPadding)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct GradebookSection<Content: View>: View {
    let title: String
    var count: Int?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                if let count {
                    Text(count, format: .number)
                        .monospacedDigit()
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .gradebookPanel(verticalPadding: count == nil ? 16 : 2)
        }
    }
}

private extension String {
    var nonEmptyOrDash: String {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "—" : trimmed
    }
}

private struct GradebookMetricCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    let value: String
    let systemImage: String
    var tint: Color = .primary

    var body: some View {
        VStack(spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Text(value)
                .font(.title2.weight(.semibold))
                .foregroundStyle(tint)
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .snappy, value: value)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

private struct MarkRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let mark: MarkbookMark
    let isExpanded: Bool
    let isCurrentSemester: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 8) {
                            subjectTitle
                            gradeText
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            subjectTitle
                            Spacer(minLength: 8)
                            gradeText
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(mark.subject)
            .accessibilityValue(String(format: NSLocalizedString("gradebook_grade_accessibility_format", comment: ""), mark.displayGrade))
            .accessibilityHint(NSLocalizedString(
                isExpanded ? "gradebook_hide_details_hint" : "gradebook_show_details_hint", comment: ""
            ))
            .accessibilityIdentifier("gradebookMark_\(mark.subject)")

            MarkDetails(mark: mark, isCurrentSemester: isCurrentSemester)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: isExpanded ? nil : 0, alignment: .top)
                .clipped()
                .opacity(isExpanded ? 1 : 0)
                .allowsHitTesting(isExpanded)
                .accessibilityHidden(!isExpanded)
        }
    }

    private var subjectTitle: some View {
        Text(mark.subject)
            .font(.body.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var gradeText: some View {
        HStack(spacing: 12) {
            Text(mark.displayGrade)
                .font(Int(mark.displayGrade) == nil ? .headline : .title3.bold())
                .monospacedDigit()
                .foregroundStyle(gradeColor)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .accessibilityHidden(true)
        }
        .layoutPriority(1)
    }

    private var gradeColor: Color {
        switch mark.displayGrade.lowercased() {
        case "зач", "зач.", "зачет", "зачёт": .green
        case "незач", "незач.", "незачет", "незачёт": .red
        default: Int(mark.displayGrade) == nil ? .primary : .accentColor
        }
    }
}

private struct MarkDetails: View {
    let mark: MarkbookMark
    let isCurrentSemester: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if mark.hasExpandedFullName {
                Text(mark.fullSubject)
                    .font(.subheadline.weight(.medium))
            }
            if !isCurrentSemester {
                VStack(alignment: .leading, spacing: 4) {
                    Text(NSLocalizedString("gradebook_teacher", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(mark.teacherNames)
                        .lineSpacing(4)
                }
                .accessibilityElement(children: .combine)
            }
            Divider()
            if !isCurrentSemester {
                detail("gradebook_date", mark.date?.nonEmptyOrDash ?? "—")
            }
            detail("gradebook_hours", mark.displayHours)
            detail("gradebook_retakes", String(mark.retakesCount))
            if mark.commonRetakes != nil || mark.commonMark != nil {
                Divider()
                if let rate = mark.commonRetakes {
                    detail("gradebook_retake_rate", rate.formatted(.percent.precision(.fractionLength(1))))
                }
                if let average = mark.averageForLastFourYearsText {
                    detail("gradebook_average_4years", average)
                }
            }
        }
        .font(.subheadline)
        .padding(.bottom, 18)
        .textSelection(.enabled)
    }

    private func detail(_ key: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(NSLocalizedString(key, comment: ""))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Text(value)
                    .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(NSLocalizedString(key, comment: ""))
                    .foregroundStyle(.secondary)
                Text(value)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension MarkbookMark {
    var teacherNames: String {
        let names = (teacher ?? "").split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return names.joined(separator: "\n").nonEmptyOrDash
    }
}

#if DEBUG
extension GradebookViewModel {
    static var previewVM: GradebookViewModel {
        let viewModel = GradebookViewModel()
        viewModel.markbook = MarkbookResponse(number: "42850012", averageMark: 9.59, markPages: [
            "3": MarkbookSemester(averageMark: 10.0, marks: [
                MarkbookMark(
                    subject: "АПЭЦ", formOfControl: "Зачет",
                    fullSubject: "Автоматизированное проектирование электрических цепей",
                    hours: "108.0", credits: 3.0, mark: "зач", date: "30.12.2025",
                    teacher: "Шилин Л. Ю.", commonMark: nil, commonRetakes: nil, retakesCount: 0
                ),
                MarkbookMark(
                    subject: "ООП", formOfControl: "Курс. работа",
                    fullSubject: "Объектно-ориентированное программирование",
                    hours: "30.0", credits: 1.0, mark: "10", date: "29.12.2025",
                    teacher: "Ючков А. К.", commonMark: 7.49, commonRetakes: 0.025, retakesCount: 0
                )
            ])
        ])
        viewModel.semesterKeys = ["3"]
        viewModel.selectedSemesterKey = "3"
        viewModel.currentCourse = 3
        return viewModel
    }
}

#Preview {
    NavigationStack {
        GradebookView(viewModel: .previewVM)
    }
}
#endif

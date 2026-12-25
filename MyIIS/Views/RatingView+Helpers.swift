import SwiftUI

extension RatingView {
    @ViewBuilder
    var deadlinesSection: some View {
        Section {
            ForEach(viewModel.deadlineItems) { item in
                disciplineDeadlineRow(for: item)
            }
        } header: {
            HStack {
                Text(NSLocalizedString("performance_deadlines_title", comment: ""))
                Spacer()
                let totalOverdue = viewModel.deadlineItems.reduce(0) { $0 + $1.overdueDeadlines.count }
                if totalOverdue > 0 {
                    Text("\(totalOverdue) просрочено")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.red, in: Capsule())
                }
            }
        }
    }

    @ViewBuilder
    private func disciplineDeadlineRow(for item: DisciplineDeadlineItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.discipline)
                        .font(.headline)
                    if let fullName = item.fullDisciplineName, fullName != item.discipline {
                        Text(fullName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if let total = item.total, total > 0 {
                    Text(String(format: NSLocalizedString("performance_lab_progress_format", comment: ""), Int64(item.submitted), Int64(total)))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(item.allSubmitted ? .green : .secondary)
                        .monospacedDigit()
                } else {
                    Text(String(format: NSLocalizedString("performance_lab_progress_simple", comment: ""), Int64(item.submitted)))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if let total = item.total, total > 0 {
                ProgressView(value: Double(min(item.submitted, total)), total: Double(total))
                    .tint(item.allSubmitted ? .green : (item.urgencyStatus == .critical ? .red : .blue))
            }

            HStack(spacing: 8) {
                if item.allSubmitted {
                    Label(NSLocalizedString("performance_all_submitted", comment: ""), systemImage: "checkmark.circle.fill")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.green)
                } else if item.deadlinesMissing {
                    Label(NSLocalizedString("performance_no_deadlines", comment: ""), systemImage: "calendar.badge.clock")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if let nearest = item.nearestDeadline {
                    let taskSuffix = item.nearestDeadlineTaskNumber.map { " (№ \($0))" } ?? ""
                    HStack(spacing: 4) {
                        Image(systemName: item.urgencyStatus.iconName)
                        Text(String(format: NSLocalizedString("performance_nearest_deadline_format", comment: ""), "\(nearest)\(taskSuffix)"))
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(item.urgencyStatus.tintColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(item.urgencyStatus.tintColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                Spacer()
            }

            if !item.overdueDeadlines.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(item.overdueDeadlines) { overdue in
                        let taskSuffix = overdue.taskNumber.map { " (№ \($0))" } ?? ""
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text("\(NSLocalizedString("performance_overdue_prefix", comment: "")) \(overdue.date)\(taskSuffix)")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    var checkpointsRatingSection: some View {
        Section {
            HStack {
                Text(NSLocalizedString("rating_total_semester", comment: ""))
                Spacer()
                Text(checkpointAbsences(viewModel.students.first?.missedHours))
                    .fontWeight(.semibold)
                    .foregroundStyle(checkpointMissedTint(viewModel.students.first?.missedHours))
                    .monospacedDigit()
            }

            if !viewModel.checkpointSummaries.isEmpty {
                ForEach(viewModel.checkpointSummaries) { summary in
                    checkpointSummaryRow(summary)
                }
            } else if viewModel.userCheckpoints.isEmpty {
                Text(NSLocalizedString("rating_checkpoints_not_found", comment: ""))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.userCheckpoints) { checkpoint in
                    HStack {
                        if let title = checkpoint.title, !title.isEmpty {
                            Text(title)
                                .fontWeight(.medium)
                        } else {
                            Text(String(format: NSLocalizedString("rating_checkpoint_format", comment: ""), Int64(checkpoint.number)))
                                .fontWeight(.medium)
                        }
                        Spacer()
                        Text(formattedGrade(checkpoint.averageGrade))
                            .foregroundStyle(gradeTint(checkpoint.averageGrade))
                            .monospacedDigit()
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(checkpointAbsences(checkpoint.missedHours))
                            .foregroundStyle(checkpointMissedTint(checkpoint.missedHours))
                            .monospacedDigit()
                    }
                }
            }
        } header: {
            Text("rating_journal_omissions")
        } footer: {
            Text("rating_journal_omissions_notice")
        }
    }

    private func checkpointSummaryRow(_ item: CheckpointSummaryItem) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                checkpointHeading(item).fixedSize()
                Spacer(minLength: 8)
                checkpointValues(item)
            }

            VStack(alignment: .leading, spacing: 4) {
                checkpointHeading(item)
                ViewThatFits(in: .horizontal) {
                    checkpointValues(item)
                    VStack(alignment: .leading, spacing: 4) {
                        checkpointMetrics(item, showsSeparator: false)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
    }

    private func checkpointHeading(_ item: CheckpointSummaryItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(checkpointTitle(item))
                .font(.body.weight(item.isTotal ? .bold : .semibold))
            if !item.isTotal, item.number != nil, item.date.first?.isNumber == true {
                Text(item.date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func checkpointValues(_ item: CheckpointSummaryItem) -> some View {
        HStack(spacing: 8) {
            checkpointMetrics(item, showsSeparator: true)
        }
        .fixedSize()
    }

    @ViewBuilder
    private func checkpointMetrics(_ item: CheckpointSummaryItem, showsSeparator: Bool) -> some View {
        if !item.isTotal, let delta = item.delta, delta != 0 {
            checkpointDelta(delta)
        }

        let count = item.expectedLabs.flatMap { $0 > 0 ? "\(item.submittedLabs)/\($0)" : nil }
            ?? item.submittedLabs.formatted()
        let labFormat = NSLocalizedString("performance_checkpoint_lab_count_format", comment: "")
        Text(String(format: labFormat, count))
            .font(.subheadline)
            .foregroundStyle(.secondary)

        Text(formattedGrade(item.averageGrade))
            .font(.body.weight(.semibold))
            .foregroundStyle(gradeTint(item.averageGrade))
            .monospacedDigit()
            .accessibilityLabel(Text("rating_average_grade"))
            .accessibilityValue(formattedGrade(item.averageGrade))

        if showsSeparator {
            Text("·").foregroundStyle(.tertiary).accessibilityHidden(true)
        }

        Text(checkpointHours(item.absences))
            .font(.subheadline)
            .foregroundStyle(checkpointMissedTint(item.absences))
            .monospacedDigit()
            .accessibilityLabel(checkpointAbsences(item.absences))
    }

    private func checkpointTitle(_ item: CheckpointSummaryItem) -> String {
        if item.isTotal {
            return NSLocalizedString("performance_checkpoint_total", comment: "")
        }
        if let number = item.number {
            return String(format: NSLocalizedString("rating_checkpoint_format", comment: ""), Int64(number))
        }
        return item.date
    }

    private func checkpointDelta(_ delta: Double) -> some View {
        let value = delta.formatted(.number.sign(strategy: .always()).precision(.fractionLength(2)))
        let tint: Color = delta > 0 ? .green : .red
        return HStack(spacing: 3) {
            Image(systemName: delta > 0 ? "arrow.up.right" : "arrow.down.right")
                .accessibilityHidden(true)
            Text(value).monospacedDigit()
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: NSLocalizedString("performance_checkpoint_delta_format", comment: ""), value))
    }

    private func checkpointHours(_ hours: Int?) -> String {
        guard let hours else { return "—" }
        return String(format: NSLocalizedString("performance_checkpoint_hours_format", comment: ""), Int64(hours))
    }

    private func checkpointAbsences(_ hours: Int?) -> String {
        guard let hours else { return "—" }
        return String(format: NSLocalizedString("performance_checkpoint_absences_format", comment: ""), Int64(hours))
    }

    func formattedGrade(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(2)))
    }

    func formattedMissed(_ value: Int?) -> String {
        guard let value else { return "—" }
        return "\(value)"
    }

    func formattedAttemptDate(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "—" }
        return RatingDateTextFormatter.format(value)
    }

    func attemptTypeTitle(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "—" : trimmed
    }

    func gradeTint(_ value: Double?) -> Color {
        guard let value else { return .secondary }
        switch value {
        case 9...:
            return .green
        case 7 ..< 9:
            return .mint
        case 5 ..< 7:
            return .orange
        default:
            return .red
        }
    }

    func checkpointMissedTint(_ value: Int?) -> Color {
        guard let value else { return .secondary }
        if value == 0 { return .green }
        if value <= 2 { return .orange }
        return .red
    }
}

enum RatingDateTextFormatter {
    static func format(_ rawValue: String) -> String {
        let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "—" }

        if let parsed = parse(raw) {
            return outputFormatter.string(from: parsed)
        }

        return raw
    }

    private static func parse(_ raw: String) -> Date? {
        if raw.allSatisfy(\.isNumber), let timestamp = Double(raw) {
            let timeInterval = raw.count >= 13 ? timestamp / 1000 : timestamp
            return Date(timeIntervalSince1970: timeInterval)
        }

        for formatter in directFormatters {
            if let date = formatter.date(from: raw) {
                return date
            }
        }

        for formatter in isoFormatters {
            if let date = formatter.date(from: raw) {
                return date
            }
        }

        return nil
    }

    private static let outputFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.timeZone = .current
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter
    }()

    private static let directFormatters: [DateFormatter] = [
        makeFormatter("dd.MM.yyyy"),
        makeFormatter("yyyy-MM-dd"),
        makeFormatter("yyyyMMdd"),
        makeFormatter("ddMMyyyy"),
        makeFormatter("yyyy-MM-dd HH:mm:ss"),
        makeFormatter("yyyy-MM-dd'T'HH:mm:ss")
    ]

    private static let isoFormatters: [ISO8601DateFormatter] = {
        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]

        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        return [basic, withFractional]
    }()

    private static func makeFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = format
        return formatter
    }
}

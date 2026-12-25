import SwiftUI

struct AttendanceSectionContainer<Content: View, EmptyView: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    let isLoading: Bool
    let errorMessage: String?
    let isEmpty: Bool
    let onRetry: () -> Void
    @ViewBuilder let emptyView: () -> EmptyView
    @ViewBuilder let content: () -> Content

    var body: some View {
        AttendanceCard(title: title, subtitle: subtitle, icon: icon) {
            if isLoading && isEmpty {
                AttendanceLoadingBlockView()
            } else if let errorMessage, isEmpty {
                AttendanceSectionErrorView(message: errorMessage, action: onRetry)
            } else if isEmpty {
                emptyView()
            } else {
                content()
            }
        }
    }
}

struct AttendanceApplicationsSection: View {
    let applications: [OmissionApplication]
    let isLoading: Bool
    let errorMessage: String?
    let onRetry: () -> Void

    var body: some View {
        AttendanceSectionContainer(
            title: NSLocalizedString("attendance_section_applications", comment: ""),
            subtitle: NSLocalizedString("attendance_section_applications_subtitle", comment: ""),
            icon: "doc.text.fill",
            isLoading: isLoading,
            errorMessage: errorMessage,
            isEmpty: applications.isEmpty,
            onRetry: onRetry
        ) {
            VStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.largeTitle)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Text(NSLocalizedString("attendance_no_applications", comment: ""))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        } content: {
            LazyVStack(spacing: 12) {
                ForEach(applications) { application in
                    AttendanceApplicationRow(application: application)
                }
            }
        }
    }
}

struct AttendanceApplicationRow: View {
    let application: OmissionApplication

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                AttendanceStatusBadge(status: application.status)
                Spacer()
                Text(application.createdDate.attendanceFormattedDate)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            AttendanceLabeledValue(
                title: NSLocalizedString("attendance_period", comment: ""),
                value: "\(application.dateFrom.attendanceFormattedDate) - \(application.dateTo.attendanceFormattedDate)",
                usesMonospacedDigits: true
            )
            AttendanceLabeledValue(title: NSLocalizedString("attendance_type", comment: ""), value: application.omissionCertificateType)

            if let rejection = application.rejectionReason?.trimmingCharacters(in: .whitespacesAndNewlines), !rejection.isEmpty {
                AttendanceLabeledValue(title: NSLocalizedString("attendance_rejection_reason", comment: ""), value: rejection)
                    .foregroundStyle(.red)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct AttendanceMonthlySummarySection: View {
    let counts: [MonthlyOmissionCount]
    let isLoading: Bool
    let errorMessage: String?
    let onRetry: () -> Void

    private var totalCount: Int {
        counts.reduce(0) { $0 + $1.omissionCount }
    }

    var body: some View {
        AttendanceSectionContainer(
            title: NSLocalizedString("attendance_section_summary", comment: ""),
            subtitle: NSLocalizedString("attendance_section_summary_subtitle", comment: ""),
            icon: "calendar.badge.clock",
            isLoading: isLoading,
            errorMessage: errorMessage,
            isEmpty: counts.isEmpty,
            onRetry: onRetry
        ) {
            AttendanceEmptyStateView(message: NSLocalizedString("attendance_no_summary", comment: ""), action: onRetry)
        } content: {
            let maxCount = max(1, counts.map(\.omissionCount).max() ?? 1)
            VStack(spacing: 14) {
                HStack {
                    Text(NSLocalizedString("attendance_total", comment: ""))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(totalCount) \(NSLocalizedString("attendance_hours_unit", comment: ""))")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                }

                VStack(spacing: 10) {
                    ForEach(counts) { item in
                        AttendanceMonthlyBarRow(month: item.month, value: item.omissionCount, maxValue: maxCount)
                    }
                }
            }
        }
    }
}

struct AttendanceMonthlyBarRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let month: String
    let value: Int
    let maxValue: Int

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    rowHeader
                    bar
                }
            } else {
                HStack(spacing: 10) {
                    Text(MonthParser.localizedTitle(from: month))
                        .font(.footnote.weight(.medium))
                        .frame(width: 80, alignment: .leading)
                    bar
                    valueText
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
        .accessibilityTextPair(
            label: MonthParser.localizedTitle(from: month),
            value: "\(value) \(NSLocalizedString("attendance_hours_unit", comment: ""))"
        )
    }

    private var rowHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(MonthParser.localizedTitle(from: month))
                .font(.footnote.weight(.medium))
            Spacer()
            valueText
        }
    }

    private var valueText: some View {
        Text("\(value) \(NSLocalizedString("attendance_hours_unit", comment: ""))")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }

    private var bar: some View {
        GeometryReader { proxy in
            let ratio = CGFloat(min(max(0, value), maxValue)) / CGFloat(max(1, maxValue))
            let width = proxy.size.width * ratio
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemFill))
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor)
                    .frame(width: value > 0 ? max(4, width) : 0)
            }
        }
        .frame(height: 12)
    }
}

struct AttendanceCertificateRow: View {
    let certificate: OmissionCertificate

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(certificate.name)
                .font(.subheadline.weight(.semibold))

            HStack(spacing: 12) {
                AttendanceLabeledValue(
                    title: NSLocalizedString("attendance_from", comment: ""),
                    value: certificate.dateFrom.attendanceFormattedDate,
                    usesMonospacedDigits: true
                )
                AttendanceLabeledValue(
                    title: NSLocalizedString("attendance_to", comment: ""),
                    value: certificate.dateTo.attendanceFormattedDate,
                    usesMonospacedDigits: true
                )
            }

            if let note = certificate.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                AttendanceLabeledValue(title: NSLocalizedString("attendance_note", comment: ""), value: note)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct AttendanceLabeledValue: View {
    let title: String
    let value: String
    var usesMonospacedDigits = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            if usesMonospacedDigits {
                Text(value)
                    .font(.subheadline)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(value)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityTextPair(label: title, value: value)
    }
}

struct AttendanceCard<Content: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.headline)
                    .foregroundStyle(.blue)
                    .frame(width: 34, height: 34)
                    .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(uiColor: .systemBackground))
                .shadow(color: Color.black.opacity(0.05), radius: 12, x: 0, y: 6)
        )
    }
}

struct AttendanceLoadingBlockView: View {
    var body: some View {
        HStack {
            Spacer()
            ProgressView()
            Spacer()
        }
        .padding(.vertical, 8)
    }
}

struct AttendanceStatusBadge: View {
    let status: String

    var body: some View {
        let style = AttendanceStatusStyle(status: status)

        return Label(style.displayText, systemImage: style.tone.iconName)
            .labelStyle(.titleAndIcon)
            .font(.caption.weight(.semibold))
            .padding(.vertical, 4)
            .padding(.horizontal, 10)
            .background(style.background, in: Capsule(style: .continuous))
            .foregroundStyle(style.foreground)
            .accessibilityLabel(style.displayText)
    }
}

struct AttendanceStatusStyle {
    let background: Color
    let foreground: Color
    let displayText: String
    let tone: AccessibilityStatusTone

    init(status: String) {
        let normalized = status.lowercased()

        switch normalized {
        case _ where normalized.contains("одобр") || normalized.contains("approved"):
            background = Color.green.opacity(0.16)
            foreground = .green
            tone = .success
        case _ where normalized.contains("отклон") || normalized.contains("reject"):
            background = Color.red.opacity(0.16)
            foreground = .red
            tone = .error
        default:
            background = Color.orange.opacity(0.16)
            foreground = .orange
            tone = .warning
        }

        displayText = status
    }
}

struct AttendanceInlineErrorBanner: View {
    let message: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(NSLocalizedString("error_partial_data", comment: ""))
                        .font(.subheadline.weight(.semibold))
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct AttendanceEmptyStateView: View {
    let message: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(NSLocalizedString("common_refresh", comment: ""), action: action)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

struct AttendanceSectionErrorView: View {
    let message: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)

            Button(NSLocalizedString("common_retry", comment: ""), action: action)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}

struct AttendanceInfoBanner: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.blue)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension Date {
    var attendanceFormattedDate: String {
        DateFormatter.attendanceFormatter.string(from: self)
    }

    var attendanceFormattedDateTime: String {
        DateFormatter.attendanceDateTimeFormatter.string(from: self)
    }
}

private extension DateFormatter {
    static let attendanceFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter
    }()

    static let attendanceDateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "dd.MM.yyyy HH:mm"
        return formatter
    }()
}

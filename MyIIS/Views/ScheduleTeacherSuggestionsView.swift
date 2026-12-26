import SwiftUI

struct ScheduleTeacherRow: View {
    let employee: ScheduleEmployeeDirectoryEntry
    let isPinned: Bool
    let onSelect: (ScheduleEmployeeDirectoryEntry) -> Void
    let onTogglePin: (ScheduleEmployeeDirectoryEntry) -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button {
                onSelect(employee)
            } label: {
                HStack(spacing: 12) {
                    teacherPhoto(for: employee)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(employee.directoryName)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let departments = employee.departmentTitle {
                            Text(departments)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let degree = employee.qualifications {
                            Text(degree)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                onTogglePin(employee)
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.subheadline)
                    .foregroundStyle(isPinned ? Color.orange : Color(uiColor: .tertiaryLabel))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                isPinned
                    ? NSLocalizedString("schedule_unpin", value: "Открепить", comment: "")
                    : NSLocalizedString("schedule_pin", value: "Закрепить", comment: "")
            )
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 10)
        .contextMenu {
            Button {
                onTogglePin(employee)
            } label: {
                Label(
                    isPinned
                        ? NSLocalizedString("schedule_unpin", value: "Открепить", comment: "")
                        : NSLocalizedString("schedule_pin", value: "Закрепить", comment: ""),
                    systemImage: isPinned ? "pin.slash" : "pin"
                )
            }
        }
    }

    private func teacherPhoto(for employee: ScheduleEmployeeDirectoryEntry) -> some View {
        Group {
            if let url = ScheduleEmployeePhotoURL.make(photoLink: employee.photoLink, employeeID: employee.id) {
                CachedAsyncImage(url: url, maxPixelSize: 96) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    teacherPlaceholder
                }
            } else {
                teacherPlaceholder
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var teacherPlaceholder: some View {
        ZStack {
            Circle().fill(Color(uiColor: .tertiarySystemGroupedBackground))
            Image(systemName: "person.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

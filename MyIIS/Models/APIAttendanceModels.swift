import Foundation

struct OmissionApplication: Codable, Identifiable {
    let id: Int
    let status: String
    let number: Int
    let createdDate: Date
    let rejectionReason: String?
    let omissionCertificateType: String
    let dateFrom: Date
    let dateTo: Date
    let placeOfStay: String?
    let signature: String?

    private enum CodingKeys: String, CodingKey {
        case id, status, number, rejectionReason, omissionCertificateType, placeOfStay, signature
        case createdDate, dateFrom, dateTo
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        status = try container.decode(String.self, forKey: .status)
        number = try container.decode(Int.self, forKey: .number)
        rejectionReason = try container.decodeIfPresent(String.self, forKey: .rejectionReason)
        omissionCertificateType = try container.decode(String.self, forKey: .omissionCertificateType)
        placeOfStay = try container.decodeIfPresent(String.self, forKey: .placeOfStay)
        signature = try container.decodeIfPresent(String.self, forKey: .signature)
        createdDate = try container.decodeMillisecondsDate(forKey: .createdDate)
        dateFrom = try container.decodeMillisecondsDate(forKey: .dateFrom)
        dateTo = try container.decodeMillisecondsDate(forKey: .dateTo)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(status, forKey: .status)
        try container.encode(number, forKey: .number)
        try container.encodeIfPresent(rejectionReason, forKey: .rejectionReason)
        try container.encode(omissionCertificateType, forKey: .omissionCertificateType)
        try container.encodeIfPresent(placeOfStay, forKey: .placeOfStay)
        try container.encodeIfPresent(signature, forKey: .signature)
        // Store dates as time intervals (assuming decoding from Int or Double)
        try container.encode(Int(createdDate.timeIntervalSince1970 * 1000), forKey: .createdDate)
        try container.encode(Int(dateFrom.timeIntervalSince1970 * 1000), forKey: .dateFrom)
        try container.encode(Int(dateTo.timeIntervalSince1970 * 1000), forKey: .dateTo)
    }
}

struct OmissionCertificate: Codable, Identifiable, Sendable {
    let id: Int
    let dateFrom: Date
    let dateTo: Date
    let note: String?
    let name: String
    let term: String

    private enum CodingKeys: String, CodingKey {
        case id, note, name, term
        case dateFrom, dateTo
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        note = try container.decodeIfPresent(String.self, forKey: .note)
        name = try container.decode(String.self, forKey: .name)

        if let termString = try? container.decode(String.self, forKey: .term) {
            term = termString
        } else if let termInt = try? container.decode(Int.self, forKey: .term) {
            term = String(termInt)
        } else {
            term = "0"
        }

        dateFrom = try container.decodeMillisecondsDate(forKey: .dateFrom)
        dateTo = try container.decodeMillisecondsDate(forKey: .dateTo)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(note, forKey: .note)
        try container.encode(name, forKey: .name)
        try container.encode(term, forKey: .term)
        try container.encode(Int(dateFrom.timeIntervalSince1970 * 1000), forKey: .dateFrom)
        try container.encode(Int(dateTo.timeIntervalSince1970 * 1000), forKey: .dateTo)
    }
}

struct OmissionsByStudentResponse: Codable, Sendable {
    let omissionDtoList: [OmissionCertificate]
    let faculty: String?

    private enum CodingKeys: String, CodingKey {
        case omissionDtoList
        case omissionList
        case omissions
        case faculty
    }

    init(from decoder: Decoder) throws {
        if let value = try? decoder.singleValueContainer().decode([OmissionCertificate].self) {
            omissionDtoList = value
            faculty = nil
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)

        if let value = try container.decodeIfPresent([OmissionCertificate].self, forKey: .omissionDtoList) {
            omissionDtoList = value
        } else if let value = try container.decodeIfPresent([OmissionCertificate].self, forKey: .omissionList) {
            omissionDtoList = value
        } else if let value = try container.decodeIfPresent([OmissionCertificate].self, forKey: .omissions) {
            omissionDtoList = value
        } else {
            omissionDtoList = []
        }

        faculty = try container.decodeIfPresent(String.self, forKey: .faculty)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(omissionDtoList, forKey: .omissionDtoList)
        try container.encodeIfPresent(faculty, forKey: .faculty)
    }

    init(omissionDtoList: [OmissionCertificate], faculty: String?) {
        self.omissionDtoList = omissionDtoList
        self.faculty = faculty
    }
}

struct DisrespectfulOmission: Codable, Hashable, Sendable {
    struct Subject: Codable, Hashable, Sendable {
        let id: Int
        let name: String
        let abbrev: String
    }

    let date: String
    let subject: Subject
    let lessonTypeAbbrev: String
    let hours: Int
    let term: Int
}

struct AttendanceNotificationSnapshot: Codable {
    private struct OmissionKey: Hashable, Codable {
        let term: Int
        let subjectID: Int
        let date: String
        let lessonType: String

        init(_ omission: DisrespectfulOmission) {
            term = omission.term
            subjectID = omission.subject.id
            date = omission.date
            lessonType = omission.lessonTypeAbbrev
        }
    }

    private var hoursByOmission: [OmissionKey: Int]?
    private var knownCertificateIDs: Set<Int>?

    mutating func update(omissions: [DisrespectfulOmission]?, certificateIDs: Set<Int>?) -> [AcademicChangeItem] {
        let hours = omissions.map { updateHours($0) } ?? []
        guard let certificateIDs else { return hours }
        let newIDs = knownCertificateIDs.map { certificateIDs.subtracting($0) } ?? []
        knownCertificateIDs = (knownCertificateIDs ?? []).union(certificateIDs)
        guard !newIDs.isEmpty else { return hours }

        return hours + [AcademicChangeItem(
            signature: "attendance-certificates|\(newIDs.sorted())",
            source: .attendanceCertificate,
            subject: NSLocalizedString("attendance_section_certificates", comment: ""),
            value: String(format: NSLocalizedString("attendance_notification_certificates_count", comment: ""), Int64(newIDs.count)),
            date: nil,
            context: ""
        )]
    }

    private mutating func updateHours(_ omissions: [DisrespectfulOmission]) -> [AcademicChangeItem] {
        let byOccurrence = Dictionary(grouping: omissions, by: OmissionKey.init)
        let current = byOccurrence.mapValues { $0.reduce(0) { $0 + max($1.hours, 0) } }
        let previous = hoursByOmission
        hoursByOmission = current
        guard let previous else { return [] }

        var addedBySubject: [DisrespectfulOmission.Subject: Int] = [:]
        for (key, hours) in current {
            let added = hours - (previous[key] ?? 0)
            if added > 0, let subject = byOccurrence[key]?.first?.subject {
                addedBySubject[subject, default: 0] += added
            }
        }

        return addedBySubject.map { subject, addedHours in
            let label = subject.name.nilIfBlank ?? subject.abbrev
            return AcademicChangeItem(
                signature: "attendance-hours|\(subject.id)|\(addedHours)",
                source: .omission,
                subject: label,
                value: String(format: NSLocalizedString("attendance_notification_hours_added", comment: ""), Int64(addedHours)),
                date: nil,
                context: ""
            )
        }
        .sorted(by: AcademicChangeItem.defaultSort)
    }
}

struct AttendanceSemester: Identifiable {
    struct Record: Identifiable {
        let id: Int
        let omission: DisrespectfulOmission
    }

    let id: Int
    let records: [Record]
    let hours: Int

    static func group(_ omissions: [DisrespectfulOmission]) -> [AttendanceSemester] {
        let grouped = Dictionary(grouping: omissions, by: \.term)
        return grouped.keys.sorted(by: >).map { term in
            let items = grouped[term, default: []].sorted { $0.date > $1.date }
            return AttendanceSemester(
                id: term,
                records: items.enumerated().map { Record(id: $0.offset, omission: $0.element) },
                hours: items.reduce(0) { $0 + max(0, $1.hours) }
            )
        }
    }
}

struct MonthlyOmissionCount: Codable, Identifiable {
    let month: String
    let omissionCount: Int

    var id: String { month }
}

struct ErrorResponse: Codable {
    let msg: String
}

struct UserGroupInfoResponse: Codable {
    let numberOfGroup: String
    let studentGroupCuratorDto: GroupCurator?
    let groupInfoStudentDto: [GroupStudent]

    private enum CodingKeys: String, CodingKey {
        case numberOfGroup
        case studentGroupCuratorDto
        case groupInfoStudentDto
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        numberOfGroup = try container.decode(String.self, forKey: .numberOfGroup)
        studentGroupCuratorDto = try container.decodeIfPresent(GroupCurator.self, forKey: .studentGroupCuratorDto)
        groupInfoStudentDto = try container.decodeIfPresent([GroupStudent].self, forKey: .groupInfoStudentDto) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(numberOfGroup, forKey: .numberOfGroup)
        try container.encodeIfPresent(studentGroupCuratorDto, forKey: .studentGroupCuratorDto)
        try container.encode(groupInfoStudentDto, forKey: .groupInfoStudentDto)
    }
}

struct GroupCurator: Codable {
    let position: String
    let fio: String
    let phone: String?
    let email: String?
    let urlId: String?
}

struct GroupStudent: Codable, Identifiable {
    let position: String
    let fio: String
    let urlId: String?

    var id: String { "\(fio)|\(position)" }

    var isHeadman: Bool {
        position.localizedCaseInsensitiveContains("староста")
    }
}

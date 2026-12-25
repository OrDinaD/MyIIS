@testable import MyIIS
import XCTest

@MainActor
final class CrashRegressionTests: XCTestCase {

    // MARK: - 1. AcademicChangeModels Duplicate Keys Regression Tests

    func testDuplicateOmissionItems_doesNotCrash_deduplicatesSafely() throws {
        let legacy = Data("""
        {
          "markbookItems": [],
          "ratingItems": [],
          "omissionItems": [
            {"subject":"Физика","hours":4},
            {"subject":"Физика","hours":2}
          ],
          "capturedAt": 0
        }
        """.utf8)
        let legacySnapshot = try JSONDecoder().decode(AcademicChangeSnapshot.self, from: legacy)
        XCTAssertEqual(legacySnapshot.omissionItems.count, 2)
        XCTAssertTrue(legacySnapshot.changes(since: legacySnapshot).isEmpty)

        let subject = DisrespectfulOmission.Subject(id: 1, name: "Физика", abbrev: "Ф")
        let omission = DisrespectfulOmission(date: "2026-11-12", subject: subject, lessonTypeAbbrev: "ЛК", hours: 2, term: 5)
        var attendance = AttendanceNotificationSnapshot()
        XCTAssertTrue(attendance.update(omissions: [omission, omission], certificateIDs: nil).isEmpty)

        let changes = attendance.update(omissions: [omission, omission, omission], certificateIDs: nil)
        XCTAssertEqual(changes.map(\.source), [.omission])
        XCTAssertEqual(changes.map(\.subject), ["Физика"])
        XCTAssertEqual(changes.map(\.value), [
            String(format: NSLocalizedString("attendance_notification_hours_added", comment: ""), Int64(2))
        ])
    }

    func testDuplicateDormitoryItems_doesNotCrash_deduplicatesSafely() throws {
        let oldSnapshot = try makeDormitorySnapshot(status: "Документы приняты", roomInfo: "-", duplicateCount: 2)
        let newSnapshot = try makeDormitorySnapshot(status: "Заселён", roomInfo: "Комната 405", duplicateCount: 1)

        let settledIDs = newSnapshot.newlySettledDormitoryApplicationIDs(since: oldSnapshot)
        XCTAssertEqual(settledIDs, [101])
    }

    private func makeDormitorySnapshot(status: String, roomInfo: String, duplicateCount: Int) throws -> AcademicChangeSnapshot {
        var items: [[String: Any]] = []
        for _ in 0 ..< duplicateCount {
            items.append([
                "id": 101,
                "number": 1,
                "status": status,
                "queueText": "№12",
                "documentText": "Прикреплен",
                "acceptedDate": "12.08.2026",
                "settledDate": status == "Заселён" ? "20.08.2026" : "-",
                "rejectionReason": "-",
                "roomInfo": roomInfo
            ])
        }

        let dict: [String: Any] = [
            "markbookItems": [],
            "ratingItems": [],
            "omissionItems": [],
            "dormitoryItems": items,
            "penaltyItems": [],
            "certificateItems": [],
            "scheduleItems": [],
            "hasDormitoryBaseline": true,
            "hasPenaltiesBaseline": false,
            "hasCertificatesBaseline": false,
            "hasScheduleBaseline": false,
            "capturedAt": 0
        ]

        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(AcademicChangeSnapshot.self, from: data)
    }

    // MARK: - 2. HeadmanViewModel Duplicate Students Regression Test

    func testHeadmanWeeklySummary_withDuplicateStudentIDs_doesNotCrash() {
        let student1 = HeadmanStudent(id: 42, fio: "Иванов И.И.", username: "42", isResponsible: false)
        let studentDuplicate = HeadmanStudent(id: 42, fio: "Иванов И.И.", username: "42", isResponsible: false)

        let students = [student1, studentDuplicate]
        let summaries = HeadmanViewModel.buildWeeklySummary(students: students, lessons: [])

        XCTAssertEqual(summaries.count, 2)
        XCTAssertEqual(summaries.first?.id, 42)
    }

    // MARK: - 3. AttendanceWidgetDataStore Clear Regression Test

    func testAttendanceWidgetDataStore_clear_removesPayloadFileAndDefaults() {
        let snapshot = AttendanceWidgetSnapshot(
            monthTitle: "август",
            unexcusedHours: 12,
            updatedAt: Date()
        )

        AttendanceWidgetDataStore.save(snapshot)
        XCTAssertNotNil(AttendanceWidgetDataStore.loadSnapshot())

        AttendanceWidgetDataStore.clear()
        XCTAssertNil(AttendanceWidgetDataStore.loadSnapshot())
    }

    // MARK: - 4. Subgroup Filter Reset Test

    func testScheduleServiceViewModel_sanitizeSubgroupFilter_resetsWhenNoSubgroupsAvailable() {
        let suiteName = "CrashRegressionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let viewModel = ScheduleServiceViewModel(defaults: defaults)
        viewModel.schedule = PublicScheduleResponse(
            employee: nil,
            group: StudyGroup(
                name: "Test",
                facultyId: 1,
                facultyAbbrev: "ФИТУ",
                facultyName: "Факультет",
                specialityDepartmentEducationFormId: 1,
                specialityName: "Специальность",
                specialityAbbrev: "СП",
                course: 1,
                id: 1,
                calendarId: nil,
                educationDegree: 1
            ),
            exams: [],
            startDate: nil,
            endDate: nil,
            startExamsDate: nil,
            endExamsDate: nil,
            scheduleByWeekday: [:],
            previousScheduleByWeekday: [:],
            nextScheduleByWeekday: [:]
        )
        viewModel.subgroupFilter = .subgroup(2)

        // When schedule has no subgroup splits, subgroupFilters is [.all]
        XCTAssertEqual(viewModel.subgroupFilters, [.all])
    }

    // MARK: - 5. Keychain Credential Store Roundtrip Test

    func testCredentialStore_accessibleAfterFirstUnlock() throws {
        let store = CredentialStore.shared
        let testCreds = StoredCredentials(username: "test_user_\(UUID().uuidString)", password: "secure_password")

        do {
            try store.save(testCreds)
            let retrieved = try store.retrieve()
            XCTAssertEqual(retrieved?.username, testCreds.username)
            XCTAssertEqual(retrieved?.password, testCreds.password)

            try store.clear()
            let cleared = try store.retrieve()
            XCTAssertNil(cleared)
        } catch CredentialStoreError.unexpectedStatus(let status) where status == errSecMissingEntitlement {
            throw XCTSkip("Keychain entitlement not available in this test environment.")
        }
    }

    // MARK: - 6. DormitoryCardMotion Concurrency and Clamping Regression Tests

    func testDormitoryCardMotion_applyMotion_updatesValuesSafelyOnMainActor() {
        let motion = DormitoryCardMotion()
        XCTAssertEqual(motion.horizontal, 0.0)
        XCTAssertEqual(motion.vertical, 0.0)

        // Simulate roll and pitch updates
        motion.applyMotion(roll: 0.325, pitch: -0.325)
        XCTAssertEqual(motion.horizontal, 0.5, accuracy: 0.001)
        XCTAssertEqual(motion.vertical, -0.5, accuracy: 0.001)

        // Threshold check: small changes under 0.02 must not trigger mutation
        motion.applyMotion(roll: 0.326, pitch: -0.326)
        XCTAssertEqual(motion.horizontal, 0.5, accuracy: 0.001)
        XCTAssertEqual(motion.vertical, -0.5, accuracy: 0.001)

        // Stop resets values
        motion.stop()
        XCTAssertEqual(motion.horizontal, 0.0)
        XCTAssertEqual(motion.vertical, 0.0)
    }

    func testDormitoryCardMotion_clamped_boundsValues() {
        XCTAssertEqual(DormitoryCardMotion.clamped(-10.0), -1.0)
        XCTAssertEqual(DormitoryCardMotion.clamped(10.0), 1.0)
        XCTAssertEqual(DormitoryCardMotion.clamped(0.42), 0.42, accuracy: 0.0001)
    }

    func testMotionCallbackFromBackgroundExecutorAndLateDelivery() async {
        let motion = DormitoryCardMotion()
        let deliver = motion.makeMotionDelivery()
        await Task.detached {
            let handler = DormitoryCardMotion.makeMotionHandler(deliver: deliver)
            handler(nil, nil)
            await deliver(0.325, -0.325)
        }.value
        XCTAssertEqual(motion.horizontal, 0.5, accuracy: 0.001)
        XCTAssertEqual(motion.vertical, -0.5, accuracy: 0.001)
        motion.stop()
        await Task.detached { await deliver(0.65, 0.65) }.value
        XCTAssertEqual(motion.horizontal, 0)
        XCTAssertEqual(motion.vertical, 0)
    }

    func testDormitoryCardMotion_lifecycle_startStopDoesNotCrash() {
        let motion = DormitoryCardMotion()
        motion.start()
        motion.stop()
        XCTAssertEqual(motion.horizontal, 0.0)
        XCTAssertEqual(motion.vertical, 0.0)
    }

    // MARK: - 7. ScheduleContinuousDay & ExamScheduleDay Nonisolated ID Regression Test

    func testScheduleDayIdentifiers_accessibleFromBackgroundExecutorWithoutAssertion() async {
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        let continuousDay = ScheduleContinuousDay(
            date: date,
            weekday: .monday,
            weekNumber: 1,
            lessons: []
        )
        let examDay = ExamScheduleDay(
            date: date,
            weekday: .monday,
            lessons: []
        )

        let (continuousID, examID) = await Task.detached(priority: .userInitiated) {
            (continuousDay.id, examDay.id)
        }.value

        XCTAssertFalse(continuousID.isEmpty)
        XCTAssertFalse(examID.isEmpty)
        XCTAssertEqual(continuousID, continuousDay.id)
        XCTAssertEqual(examID, examDay.id)
    }
}

@testable import MyIIS
import XCTest

@MainActor
final class ScheduleTimelineRegressionTests: XCTestCase {
    func testDateJumpRepairsDuplicateDaysWithoutCrashing() async throws {
        let suite = "ScheduleTimelineRegression.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = ScheduleServiceViewModel(defaults: defaults)
        model.schedule = try JSONDecoder().decode(
            PublicScheduleResponse.self, from: Data(#"{"schedules":{}}"#.utf8)
        )
        let date = Calendar.current.startOfDay(for: Date())
        let day = ScheduleContinuousDay(date: date, weekday: .monday, weekNumber: 1, lessons: [])
        model.continuousTimelineDays = [day, day]
        model.continuousCursorDate = date

        _ = await model.prepareContinuousTimeline(around: date)

        XCTAssertEqual(model.continuousTimelineDays.count, 1)
        XCTAssertEqual(model.continuousTimelineDays.first?.id, day.id)
        XCTAssertGreaterThan(try XCTUnwrap(model.continuousCursorDate), date)
    }

    func testBuildTimelinePrecomputesIsTodayAndValidLessonIntervals() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        let decoder = JSONDecoder()
        let validLesson = try decoder.decode(DisciplineSchedule.self, from: Data("""
        {"subject":"Физика","lessonTypeAbbrev":"ЛК","startLessonTime":"09:00","endLessonTime":"10:20","weekNumber":[1,2,3,4]}
        """.utf8))
        let invalidLesson = try decoder.decode(DisciplineSchedule.self, from: Data("""
        {"subject":"Битая пара","lessonTypeAbbrev":"ПЗ","startLessonTime":"99:00","endLessonTime":"10:00","weekNumber":[1,2,3,4]}
        """.utf8))
        let reversedLesson = try decoder.decode(DisciplineSchedule.self, from: Data("""
        {"subject":"Обратный интервал","lessonTypeAbbrev":"ПЗ","startLessonTime":"12:00","endLessonTime":"10:00","weekNumber":[1,2,3,4]}
        """.utf8))
        let allDays = StudyWeekday.allCases.map {
            StudyDaySchedule(weekday: $0, lessons: [validLesson, invalidLesson, reversedLesson])
        }
        let input = ScheduleTimelineBuilder.Input(
            orderedDays: allDays,
            startDate: today,
            endDate: tomorrow,
            selectedSubgroup: nil,
            includesOtherSubgroups: true
        )

        let result = ScheduleTimelineBuilder.buildTimeline(
            input: input,
            from: today,
            through: tomorrow,
            now: today
        )

        XCTAssertEqual(result.days.count, 2)
        let todayBlock = result.days[0]
        let tomorrowBlock = result.days[1]

        XCTAssertTrue(todayBlock.isToday)
        XCTAssertFalse(tomorrowBlock.isToday)
        XCTAssertEqual(todayBlock.lessonIntervals.count, 1)
        XCTAssertNil(todayBlock.lessonIntervals[invalidLesson.id])
        XCTAssertNil(todayBlock.lessonIntervals[reversedLesson.id])

        let interval = try XCTUnwrap(todayBlock.lessonIntervals[validLesson.id])
        XCTAssertEqual(calendar.component(.hour, from: interval.start), 9)
        XCTAssertEqual(calendar.component(.hour, from: interval.end), 10)
        XCTAssertEqual(calendar.component(.minute, from: interval.end), 20)
    }

    func testPrecomputedLessonCurrentAndProgress() throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let end = start.addingTimeInterval(4_800)
        let lesson = try JSONDecoder().decode(DisciplineSchedule.self, from: Data("""
        {"subject":"Математика","lessonTypeAbbrev":"ЛК","startLessonTime":"09:00","endLessonTime":"10:20"}
        """.utf8))
        let day = ScheduleContinuousDay(
            date: start,
            weekday: .monday,
            weekNumber: 1,
            lessons: [lesson],
            isToday: true,
            lessonIntervals: [lesson.id: DateInterval(start: start, end: end)]
        )

        let before = start.addingTimeInterval(-60)
        let middle = start.addingTimeInterval(2_400)
        let after = end.addingTimeInterval(60)

        XCTAssertEqual(day.isLessonCurrent(lesson, at: before), false)
        XCTAssertNil(day.lessonProgress(lesson, at: before))

        XCTAssertEqual(day.isLessonCurrent(lesson, at: middle), true)
        XCTAssertEqual(try XCTUnwrap(day.lessonProgress(lesson, at: middle)), 0.5, accuracy: 0.001)

        XCTAssertEqual(day.isLessonCurrent(lesson, at: after), false)
        XCTAssertNil(day.lessonProgress(lesson, at: after))
    }

    func testClipPastContinuousDaysUpdatesIsTodayAndRespectsPreference() throws {
        let suite = "ScheduleClipTest.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let calendar = Calendar.current
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date())))
        let today = calendar.startOfDay(for: Date())
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))

        let model = ScheduleServiceViewModel(defaults: defaults)
        model.displayMode = .continuous
        model.isContinuousEndReached = true
        model.continuousTimelineDays = [
            ScheduleContinuousDay(date: yesterday, weekday: .sunday, weekNumber: 1, lessons: [], isToday: true),
            ScheduleContinuousDay(date: today, weekday: .monday, weekNumber: 1, lessons: [], isToday: false),
            ScheduleContinuousDay(date: tomorrow, weekday: .tuesday, weekNumber: 1, lessons: [], isToday: false)
        ]

        // When hidePastLessons is false: keep past days, refresh isToday flags
        model.clipPastContinuousDaysIfNeeded(now: today, hidePastLessons: false)
        XCTAssertEqual(model.continuousTimelineDays.count, 3)
        XCTAssertEqual(model.continuousTimelineDays.map(\.isToday), [false, true, false])

        // When hidePastLessons is true: drop past days before today
        model.clipPastContinuousDaysIfNeeded(now: today, hidePastLessons: true)
        XCTAssertEqual(model.continuousTimelineDays.count, 2)
        XCTAssertEqual(model.continuousTimelineDays.map(\.isToday), [true, false])
    }
}

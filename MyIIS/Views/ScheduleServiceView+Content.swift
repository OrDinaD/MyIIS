import SwiftUI

extension ScheduleServiceView {
    // MARK: - Header Info Bar

    @ViewBuilder
    var scheduleHeaderInfoBar: some View {
        if let subtitle = viewModel.scheduleHeaderSubtitle {
            ViewThatFits(in: .horizontal) {
                Text(verbatim: "🎓 \(subtitle.standard)").fixedSize()
                Text(subtitle.standard).fixedSize()
                Text(subtitle.compact).fixedSize()
                Text(subtitle.standard).fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text(subtitle.standard))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
        }
    }

    // MARK: - Schedule Content

    @ViewBuilder
    func scheduleContent(scrollProxy: ScrollViewProxy) -> some View {
        switch viewModel.displayMode {
        case .continuous:
            continuousContent(scrollProxy: scrollProxy)
        case .byDay:
            byDayContent
        case .exams:
            examsContent
        }

        if viewModel.isCurrentModeEmpty {
            if viewModel.displayMode == .continuous && viewModel.isLoadingContinuousChunk {
                scheduleSkeletonView
            } else {
                scheduleUnavailableView
            }
        }
    }

    private var adaptiveDayColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 340, maximum: 560), spacing: 16, alignment: .top)]
    }

    @ViewBuilder
    private func continuousContent(scrollProxy: ScrollViewProxy) -> some View {
        Group {
            if !viewModel.pastContinuousDays.isEmpty && !hidePastLessons {
                DisclosureGroup {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(viewModel.pastContinuousDays) { day in
                            continuousDayBlock(day, isPast: true)
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    Label(
                        NSLocalizedString("services_schedule_past_lessons", comment: "Прошедшие занятия"),
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.headline)
                    .foregroundStyle(.secondary)
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            if viewModel.hasFinishedLessonsToday {
                Text(NSLocalizedString("services_schedule_no_more_today", comment: ""))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            }

            if horizontalSizeClass == .regular {
                LazyVGrid(columns: adaptiveDayColumns, alignment: .leading, spacing: 24) {
                    upcomingContinuousDayItems
                }
            } else {
                upcomingContinuousDayItems
            }
        }
    }

    private var upcomingContinuousDayItems: some View {
        ForEach(viewModel.upcomingContinuousDays) { day in
            continuousDayBlock(day, isPast: false)
                .onAppear {
                    viewModel.loadMoreContinuousDaysIfNeeded(lastVisibleDayID: day.id)
                }
        }
    }

    private func continuousDayBlock(_ day: ScheduleContinuousDay, isPast: Bool) -> some View {
        let now = Date()
        return VStack(alignment: .leading, spacing: 8) {
            Text(viewModel.continuousDayTitle(for: day))
                .font(.title3.weight(.bold))
                .foregroundStyle(day.isToday ? Color.accentColor : (isPast ? .secondary : .primary))
                .accessibilityAddTraits(.isHeader)

            ForEach(day.lessons) { lesson in
                let isCurrent: Bool = {
                    guard !isPast else { return false }
                    if let precomputed = day.isLessonCurrent(lesson, at: now) {
                        return precomputed
                    }
                    return viewModel.isLessonCurrent(lesson, on: day.weekday, for: day.date)
                }()
                let progress: Double? = {
                    guard !isPast else { return nil }
                    if !day.lessonIntervals.isEmpty {
                        return day.lessonProgress(lesson, at: now)
                    }
                    return viewModel.currentLessonProgress(lesson, on: day.weekday, for: day.date)
                }()
                ScheduleLessonCard(
                    lesson: lesson,
                    isCurrent: isCurrent,
                    progress: progress,
                    isPast: isPast,
                    isOtherSubgroup: viewModel.isOtherSubgroupLesson(lesson),
                    isTeacherSchedule: viewModel.mode == .teacher,
                    cardDensity: lessonCardDensity(for: lesson),
                    showsMidPairBreaks: showsMidPairBreaks,
                    onDetailsTap: {
                        selectedExamLesson = lesson
                    }
                )
            }
        }
    }

    private var byDayContent: some View {
        VStack(alignment: .leading, spacing: 32) {
            if viewModel.shouldShowWeekFilter {
                Menu {
                    ForEach(viewModel.weekFilters) { filter in
                        Button {
                            viewModel.weekFilter = filter
                        } label: {
                            HStack {
                                Text(filter.localizedTitle)
                                if viewModel.weekFilter == filter {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(
                        "\(NSLocalizedString("services_schedule_week_filter", value: "Неделя", comment: "")): \(viewModel.weekFilter.localizedTitle)",
                        systemImage: "calendar.badge.clock"
                    )
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if horizontalSizeClass == .regular {
                LazyVGrid(columns: adaptiveDayColumns, alignment: .leading, spacing: 24) {
                    byDayItems
                }
            } else {
                byDayItems
            }
        }
    }

    private var byDayItems: some View {
        ForEach(viewModel.displayedDays, id: \.weekday) { day in
            VStack(alignment: .leading, spacing: 8) {
                Text(viewModel.dayTitle(for: day))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)

                ForEach(day.lessons) { lesson in
                    ScheduleLessonCard(
                        lesson: lesson,
                        isCurrent: false,
                        progress: nil,
                        isPast: false,
                        isOtherSubgroup: viewModel.isOtherSubgroupLesson(lesson),
                        isTeacherSchedule: viewModel.mode == .teacher,
                        weeksText: ScheduleServiceViewModel.weeksBadgeText(for: lesson),
                        cardDensity: lessonCardDensity(for: lesson),
                        showsMidPairBreaks: showsMidPairBreaks,
                        onDetailsTap: {
                            selectedExamLesson = lesson
                        }
                    )
                }
            }
        }
    }

    private var examsContent: some View {
        Group {
            if !viewModel.pastExamDays.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(viewModel.pastExamDays) { day in
                            examDayBlock(day, isPast: true)
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    Label(
                        NSLocalizedString("services_schedule_past_exams", comment: "Пройденные экзамены"),
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.headline)
                    .foregroundStyle(.secondary)
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            if horizontalSizeClass == .regular {
                LazyVGrid(columns: adaptiveDayColumns, alignment: .leading, spacing: 24) {
                    ForEach(viewModel.upcomingExamDays) { day in
                        examDayBlock(day, isPast: false)
                    }
                }
            } else {
                ForEach(viewModel.upcomingExamDays) { day in
                    examDayBlock(day, isPast: false)
                }
            }
        }
    }

    private func examDayBlock(_ day: ExamScheduleDay, isPast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(viewModel.examDayTitle(for: day))
                .font(.title3.weight(.bold))
                .foregroundStyle(examDayTitleColor(for: day))
                .accessibilityAddTraits(.isHeader)

            ForEach(day.lessons) { exam in
                ScheduleLessonCard(
                    lesson: exam,
                    isCurrent: false,
                    progress: nil,
                    isPast: isPast || viewModel.isExamPast(exam, on: day.date),
                    isOtherSubgroup: viewModel.isOtherSubgroupLesson(exam),
                    isTeacherSchedule: viewModel.mode == .teacher,
                    cardDensity: cardDensity,
                    showsMidPairBreaks: showsMidPairBreaks,
                    onDetailsTap: {
                        selectedExamLesson = exam
                    }
                )
            }
        }
    }

    // MARK: - Empty States

    private func lessonCardDensity(for lesson: DisciplineSchedule) -> ScheduleCardDensity {
        if viewModel.isOtherSubgroupLesson(lesson), otherSubgroupDisplay == .compact {
            return .compact
        }
        return cardDensity
    }

    private func examDayTitleColor(for day: ExamScheduleDay) -> Color {
        if !day.lessons.isEmpty,
           day.lessons.allSatisfy({ viewModel.isExamPast($0, on: day.date) }) {
            return .secondary
        }
        return Calendar.current.isDateInTomorrow(day.date) ? .red : .primary
    }
}

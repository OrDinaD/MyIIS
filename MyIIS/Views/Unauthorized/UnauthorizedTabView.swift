import SwiftUI

enum UnauthorizedAppTab: String, CaseIterable, Identifiable {
    case schedule
    case rating
    case services

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .schedule: return "calendar"
        case .rating: return "chart.bar.fill"
        case .services: return "square.grid.2x2.fill"
        }
    }

    var title: String {
        switch self {
        case .schedule: return NSLocalizedString("tab_schedule", comment: "")
        case .rating: return NSLocalizedString("unauthorized_rating_title", comment: "")
        case .services: return NSLocalizedString("tab_services", comment: "")
        }
    }
}

struct UnauthorizedTabView: View {
    private var router = AppRouter.shared
    @State private var schedule = ScheduleServiceViewModel()
    @State private var selectedTab: UnauthorizedAppTab = .schedule

    var body: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: modernSelection) {
                Tab(LocalizedStringKey("tab_schedule"), systemImage: AppTab.schedule.icon, value: AppTab.schedule) {
                    NavigationStack {
                        ScheduleServiceView(viewModel: schedule, openDirectory: { router.selectedTab = .search })
                    }
                }
                Tab(LocalizedStringKey("unauthorized_rating_title"), systemImage: AppTab.rating.icon, value: AppTab.rating) {
                    UnauthorizedRatingView()
                }
                Tab(LocalizedStringKey("tab_services"), systemImage: AppTab.others.icon, value: AppTab.others) {
                    OthersTabView()
                }
                Tab(value: AppTab.search, role: .search) {
                    ScheduleSearchTab(model: schedule)
                }
            }
            .platformTabNavigation()
            .automaticTabBarAppearance()
            .appBackground()
            .reduceMotionSensitive()
        } else {
            baseTabView
                .onChange(of: router.selectedTab) { _, newValue in syncWithAppTab(newValue) }
                .onAppear { syncWithAppTab(router.selectedTab) }
        }
    }

    private var modernSelection: Binding<AppTab> {
        Binding(
            get: {
                switch router.selectedTab {
                case .schedule, .rating, .others, .search: router.selectedTab
                default: .schedule
                }
            },
            set: { router.selectedTab = $0 }
        )
    }

    private func syncWithAppTab(_ appTab: AppTab) {
        switch appTab {
        case .schedule:
            selectedTab = .schedule
        case .rating:
            selectedTab = .rating
        case .others:
            selectedTab = .services
        default:
            break
        }
    }

    private var baseTabView: some View {
        TabView(selection: tabBinding) {
            NavigationStack {
                ScheduleServiceView()
            }
                .tag(UnauthorizedAppTab.schedule)
                .tabItem { Label(UnauthorizedAppTab.schedule.title, systemImage: UnauthorizedAppTab.schedule.icon) }

            UnauthorizedRatingView()
                .tag(UnauthorizedAppTab.rating)
                .tabItem { Label(UnauthorizedAppTab.rating.title, systemImage: UnauthorizedAppTab.rating.icon) }

            OthersTabView()
                .tag(UnauthorizedAppTab.services)
                .tabItem { Label(UnauthorizedAppTab.services.title, systemImage: UnauthorizedAppTab.services.icon) }
        }
        .automaticTabBarAppearance()
        .appBackground()
        .reduceMotionSensitive()
    }

    private var tabBinding: Binding<UnauthorizedAppTab> {
        Binding(
            get: { selectedTab },
            set: { newTab in
                selectedTab = newTab
                switch newTab {
                case .schedule:
                    router.selectedTab = .schedule
                case .rating:
                    router.selectedTab = .rating
                case .services:
                    router.selectedTab = .others
                }
            }
        )
    }
}

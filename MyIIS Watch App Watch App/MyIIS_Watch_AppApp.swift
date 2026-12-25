import SwiftUI

@main
struct MyIISWatchApp: App {
    @StateObject private var scheduleReceiver = WatchScheduleReceiver.shared

    var body: some Scene {
        WindowGroup {
            ContentView(receiver: scheduleReceiver)
                .task { await scheduleReceiver.start() }
        }
        .backgroundTask(.watchConnectivity) {
            await WatchScheduleReceiver.shared.activate()
        }
    }
}

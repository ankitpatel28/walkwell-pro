import SwiftUI

@main
struct WalkWellProApp: App {
    @StateObject private var activity = ActivityStore()

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .environmentObject(activity)
                .preferredColorScheme(.light)
        }
    }
}
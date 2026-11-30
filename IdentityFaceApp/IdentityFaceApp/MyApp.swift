import SwiftUI

@main
struct MyApp: App {
    @State private var store = AppStore.shared

    init() {
        NotificationService.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(.appBlue)
                .task {
                    await NotificationService.shared.requestAuthorization()
                    NotificationService.shared.scheduleReminders(for: store.data.subscriptions)
                }
        }
    }
}

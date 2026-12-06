import SwiftUI
import LockCore

@main
struct LockAppApp: App {
    @State private var model = AppModel.live()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environment(model)
        }
    }
}

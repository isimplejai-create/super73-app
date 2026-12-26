import SwiftUI

@main
struct Super73App: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            #if targetEnvironment(simulator)
            if let demo = Demo.asked {
                DemoView(demo).preferredColorScheme(.dark)
            } else {
                root
            }
            #else
            root
            #endif
        }
    }

    private var root: some View {
        RootView()
            .environmentObject(model)
            .preferredColorScheme(.dark)
    }
}

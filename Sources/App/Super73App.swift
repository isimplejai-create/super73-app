import SwiftUI

@main
struct Super73App: App {
    @StateObject private var model = AppModel()
    @StateObject private var pit = Cockpit()

    var body: some Scene {
        WindowGroup {
            #if targetEnvironment(simulator)
            if let demo = Demo.asked {
                DemoView(demo: demo, model: model, pit: pit)
            } else {
                root
            }
            #else
            root
            #endif
        }
    }

    private var root: some View {
        BladeRoot(pit: pit)
            .environmentObject(model)
            .preferredColorScheme(.dark)
    }
}

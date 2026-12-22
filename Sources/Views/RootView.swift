import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            RideView()
                .tabItem { Label("Ride", systemImage: "speedometer") }
            WheelieView()
                .tabItem { Label("Wheelie", systemImage: "bolt.circle") }
            RideLogView()
                .tabItem { Label("Rides", systemImage: "list.bullet") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .onChange(of: scenePhase) { newPhase in
            model.scenePhaseChanged(newPhase)
        }
    }
}

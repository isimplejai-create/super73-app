import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab = Screen.ride

    private enum Screen: Hashable { case ride, wheelie, rides, settings }

    var body: some View {
        TabView(selection: $tab) {
            RideView()
                .tabItem { Label("Ride", systemImage: "speedometer") }
                .tag(Screen.ride)
            WheelieView()
                .tabItem { Label("Wheelie", systemImage: "bolt.circle") }
                .tag(Screen.wheelie)
            RideLogView()
                .tabItem { Label("Rides", systemImage: "list.bullet") }
                .tag(Screen.rides)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Screen.settings)
        }
        .onChange(of: tab) { newTab in
            // STOP is on the wheelie screen, so the assist never runs without it.
            if newTab != .wheelie { model.wheelie.leaveScreen() }
        }
        .onChange(of: scenePhase) { newPhase in
            model.scenePhaseChanged(newPhase)
        }
    }
}

import SwiftUI

@main
struct PunktirApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .environment(\.locale, BelarusTime.locale)
                .environment(\.timeZone, BelarusTime.timeZone)
                .onOpenURL { url in
                    appState.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        appState.reconcilePhases()
                        Task {
                            await appState.refreshNotificationStatus()
                            await appState.syncLiveActivity()
                        }
                    case .background:
                        appState.persist()
                    default:
                        break
                    }
                }
        }
    }
}

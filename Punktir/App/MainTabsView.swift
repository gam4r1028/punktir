import SwiftUI

/// Системная панель использует Liquid Glass на новых iOS и нативный fallback.
struct MainTabsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        TabView(selection: $appState.selectedTab) {
            ForEach(AppTab.allCases) { tab in
                tabContent(tab)
                    .tabItem {
                        Label(tab.title, systemImage: tab.icon)
                            .accessibilityIdentifier("tab.\(tab.rawValue)")
                    }
                    .tag(tab)
            }
        }
        .tint(Theme.accent)
        .onChange(of: appState.selectedTab) { _, _ in
            Haptics.selection(enabled: appState.settings.hapticsEnabled)
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: AppTab) -> some View {
        switch tab {
        case .route: RouteTabView()
        case .journey: JourneyTabView()
        case .map: CityMapTabView()
        case .companion: CompanionTabView()
        }
    }
}

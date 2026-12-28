import SwiftUI

/// Основная оболочка с четырьмя вкладками и собственной Liquid Glass панелью.
/// Вкладки создаются лениво и затем сохраняют своё состояние при переключении.
struct MainTabsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.motionSettings) private var motion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Namespace private var tabNamespace
    @State private var visitedTabs: Set<AppTab> = [.route]

    var body: some View {
        ZStack {
            ForEach(AppTab.allCases) { tab in
                if visitedTabs.contains(tab) {
                    tabContent(tab)
                        .opacity(appState.selectedTab == tab ? 1 : 0)
                        .allowsHitTesting(appState.selectedTab == tab)
                        .accessibilityHidden(appState.selectedTab != tab)
                        .zIndex(appState.selectedTab == tab ? 1 : 0)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            tabBar
        }
        .onChange(of: appState.selectedTab, initial: true) { _, newTab in
            visitedTabs.insert(newTab)
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: AppTab) -> some View {
        switch tab {
        case .route:
            RouteTabView()
        case .journey:
            JourneyTabView()
        case .map:
            CityMapTabView()
        case .companion:
            CompanionTabView()
        }
    }

    // MARK: - Tab bar

    private var tabBar: some View {
        Group {
            if #available(iOS 26.0, *), !reduceTransparency {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 6) {
                        ForEach(AppTab.allCases) { tab in
                            glassTabButton(tab)
                        }
                    }
                    .padding(6)
                    .padding(.horizontal, 4)
                }
            } else {
                HStack(spacing: 6) {
                    ForEach(AppTab.allCases) { tab in
                        plainTabButton(tab)
                    }
                }
                .padding(6)
                .glassSurface(cornerRadius: 31)
                .padding(.horizontal, 14)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(alignment: .bottom) {
            LinearGradient(
                colors: [Theme.background.opacity(0), Theme.background.opacity(0.92)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 112)
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private func glassTabButton(_ tab: AppTab) -> some View {
        let button = tabButtonLabel(tab, selectedForeground: .white)
            .buttonStyle(.plain)
            .accessibilityLabel(tab.title)
            .accessibilityAddTraits(appState.selectedTab == tab ? [.isSelected, .isButton] : .isButton)
            .accessibilityIdentifier("tab.\(tab.rawValue)")

        if appState.selectedTab == tab {
            button
                .glassEffect(.regular.tint(Theme.accent).interactive(), in: Capsule())
                .glassEffectID("tab-selected-\(tab.rawValue)", in: tabNamespace)
        } else {
            button
                .glassEffect(.regular.interactive(), in: Capsule())
                .glassEffectUnion(id: "tabbar-unselected", in: tabNamespace)
        }
    }

    private func plainTabButton(_ tab: AppTab) -> some View {
        tabButtonLabel(tab, selectedForeground: .white)
            .background {
                if appState.selectedTab == tab {
                    Capsule().fill(Theme.accentGradient)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tab.title)
            .accessibilityAddTraits(appState.selectedTab == tab ? [.isSelected, .isButton] : .isButton)
            .accessibilityIdentifier("tab.\(tab.rawValue)")
    }

    private func tabButtonLabel(_ tab: AppTab, selectedForeground: Color) -> some View {
        let selected = appState.selectedTab == tab
        return Button {
            select(tab)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tab.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .frame(height: 22)
                Text(tab.title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                }
            }
            .foregroundStyle(selected ? selectedForeground : Theme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .padding(.horizontal, 2)
            .contentShape(Capsule())
        }
    }

    private func select(_ tab: AppTab) {
        guard appState.selectedTab != tab else { return }
        Haptics.selection(enabled: appState.settings.hapticsEnabled)
        if motion.animationsEnabled {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                appState.selectedTab = tab
            }
        } else {
            appState.selectedTab = tab
        }
    }
}

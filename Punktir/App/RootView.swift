import SwiftUI

/// Корневой экран: фон, онбординг или основная оболочка, тосты и запрос
/// добавления подарка в расходы. Здесь же применяются тема, размер текста
/// и настройки движения.
struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motion: MotionSettings {
        MotionSettings(animationsEnabled: appState.settings.animationsEnabled && !reduceMotion)
    }

    private var preferredScheme: ColorScheme? {
        switch appState.settings.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var body: some View {
        ZStack {
            AppBackground()

            if appState.onboardingCompleted {
                MainTabsView()
                    .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }

            if let toast = appState.toast {
                VStack {
                    Spacer()
                    ToastView(
                        toast: toast,
                        onDismiss: { appState.dismissToast() },
                        onUndo: { appState.undoDeleteExpense() }
                    )
                    .padding(.bottom, appState.onboardingCompleted ? 98 : 26)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(50)
            }
        }
        .environment(\.motionSettings, motion)
        .preferredColorScheme(preferredScheme)
        .modifier(DynamicTypeSettingModifier(mode: appState.settings.textSize))
        .sheet(item: $appState.giftExpensePrompt) { prompt in
            GiftExpensePromptSheet(prompt: prompt)
                .environmentObject(appState)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: appState.onboardingCompleted) { _, completed in
            if completed {
                appState.selectedTab = .route
            }
        }
        .onChange(of: appState.settings.appearance) { _, _ in
            Haptics.selection(enabled: appState.settings.hapticsEnabled)
        }
    }
}

/// Пользовательский размер текста. В режиме «Как в системе» значение не
/// переопределяется, поэтому системный Dynamic Type продолжает работать.
private struct DynamicTypeSettingModifier: ViewModifier {
    let mode: SettingsTextSize

    @ViewBuilder
    func body(content: Content) -> some View {
        switch mode {
        case .system:
            content
        case .large:
            content.dynamicTypeSize(.xLarge)
        case .extraLarge:
            content.dynamicTypeSize(.accessibility1)
        }
    }
}

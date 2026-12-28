import SwiftUI
import UIKit

/// Цветовая система «Пунктира». Все цвета адаптируются к светлой и тёмной теме
/// и не зависят от сторонних библиотек.
enum Theme {
    static let accent = Color("AccentColor")
    static let accentDeep = Color(light: UIColor(red: 0.07, green: 0.30, blue: 0.86, alpha: 1), dark: UIColor(red: 0.36, green: 0.62, blue: 1.0, alpha: 1))
    static let accentSoft = Color(light: UIColor(red: 0.88, green: 0.93, blue: 1.0, alpha: 1), dark: UIColor(red: 0.11, green: 0.20, blue: 0.36, alpha: 1))
    static let cyan = Color(light: UIColor(red: 0.05, green: 0.55, blue: 0.76, alpha: 1), dark: UIColor(red: 0.42, green: 0.86, blue: 1.0, alpha: 1))
    static let violet = Color(light: UIColor(red: 0.42, green: 0.30, blue: 0.86, alpha: 1), dark: UIColor(red: 0.67, green: 0.58, blue: 1.0, alpha: 1))

    static let background = Color(light: UIColor(red: 0.953, green: 0.965, blue: 0.988, alpha: 1), dark: UIColor(red: 0.027, green: 0.051, blue: 0.102, alpha: 1))
    static let backgroundElevated = Color(light: UIColor(red: 0.985, green: 0.990, blue: 1.0, alpha: 1), dark: UIColor(red: 0.047, green: 0.086, blue: 0.157, alpha: 1))
    static let surface = Color(light: UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.86), dark: UIColor(red: 0.067, green: 0.110, blue: 0.196, alpha: 0.82))
    static let surfaceStrong = Color(light: UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.98), dark: UIColor(red: 0.082, green: 0.133, blue: 0.231, alpha: 0.98))
    static let surfaceMuted = Color(light: UIColor(red: 0.93, green: 0.95, blue: 0.98, alpha: 1), dark: UIColor(red: 0.095, green: 0.145, blue: 0.245, alpha: 1))

    static let textPrimary = Color(light: UIColor(red: 0.055, green: 0.106, blue: 0.200, alpha: 1), dark: UIColor(red: 0.953, green: 0.969, blue: 1.0, alpha: 1))
    static let textSecondary = Color(light: UIColor(red: 0.298, green: 0.380, blue: 0.490, alpha: 1), dark: UIColor(red: 0.639, green: 0.710, blue: 0.831, alpha: 1))
    static let textTertiary = Color(light: UIColor(red: 0.455, green: 0.525, blue: 0.620, alpha: 1), dark: UIColor(red: 0.475, green: 0.549, blue: 0.675, alpha: 1))

    static let positive = Color(light: UIColor(red: 0.055, green: 0.580, blue: 0.380, alpha: 1), dark: UIColor(red: 0.260, green: 0.870, blue: 0.600, alpha: 1))
    static let warning = Color(light: UIColor(red: 0.800, green: 0.455, blue: 0.060, alpha: 1), dark: UIColor(red: 1.0, green: 0.745, blue: 0.345, alpha: 1))
    static let danger = Color(light: UIColor(red: 0.800, green: 0.200, blue: 0.220, alpha: 1), dark: UIColor(red: 1.0, green: 0.435, blue: 0.455, alpha: 1))

    static let stroke = Color(light: UIColor(red: 0.06, green: 0.14, blue: 0.30, alpha: 0.10), dark: UIColor(white: 1.0, alpha: 0.11))
    static let strokeStrong = Color(light: UIColor(red: 0.06, green: 0.14, blue: 0.30, alpha: 0.18), dark: UIColor(white: 1.0, alpha: 0.20))

    static let cardRadius: CGFloat = 24
    static let smallRadius: CGFloat = 16

    static let heroGradient = LinearGradient(
        colors: [
            Color(light: UIColor(red: 0.090, green: 0.290, blue: 0.760, alpha: 1), dark: UIColor(red: 0.075, green: 0.200, blue: 0.520, alpha: 1)),
            Color(light: UIColor(red: 0.060, green: 0.520, blue: 0.780, alpha: 1), dark: UIColor(red: 0.050, green: 0.390, blue: 0.620, alpha: 1))
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let accentGradient = LinearGradient(
        colors: [accentDeep, cyan],
        startPoint: .leading,
        endPoint: .trailing
    )
}

extension Color {
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

extension DataStatus {
    var tint: Color {
        switch self {
        case .live: return Theme.positive
        case .cached: return Theme.warning
        case .manual: return Theme.violet
        case .unavailable: return Theme.textTertiary
        case .error: return Theme.danger
        }
    }
}

extension TripPhase {
    var tint: Color {
        switch self {
        case .planning, .routeSelected: return Theme.accent
        case .ticketsPurchased, .preparation: return Theme.violet
        case .outbound, .transfer, .returnTrip, .returnTransfer: return Theme.cyan
        case .arrival, .inCity: return Theme.positive
        case .returnPreparation: return Theme.warning
        case .completed: return Theme.textSecondary
        }
    }
}

extension ExpenseCategory {
    var tint: Color {
        switch self {
        case .tickets: return Theme.accent
        case .gifts: return Theme.violet
        case .food: return Theme.warning
        case .drinks: return Theme.cyan
        case .transport: return Theme.positive
        case .entertainment: return Theme.danger
        case .other: return Theme.textSecondary
        }
    }
}

/// Фон приложения: мягкий градиент и цветовые пятна. При включённом
/// «Уменьшении прозрачности» остаётся ровный непрозрачный фон.
struct AppBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if !reduceTransparency {
                GeometryReader { proxy in
                    let size = proxy.size
                    ZStack {
                        RadialGradient(
                            colors: [Theme.accent.opacity(0.22), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: size.width * 0.75
                        )
                        .frame(width: size.width * 1.4, height: size.width * 1.4)
                        .position(x: size.width * 0.95, y: -size.height * 0.02)

                        RadialGradient(
                            colors: [Theme.cyan.opacity(0.16), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: size.width * 0.65
                        )
                        .frame(width: size.width * 1.3, height: size.width * 1.3)
                        .position(x: size.width * 0.02, y: size.height * 0.62)

                        RadialGradient(
                            colors: [Theme.violet.opacity(0.13), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: size.width * 0.55
                        )
                        .frame(width: size.width * 1.2, height: size.width * 1.2)
                        .position(x: size.width * 0.62, y: size.height * 1.02)
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
    }
}

/// Параметры движения интерфейса с учётом системного «Уменьшения движения»
/// и пользовательской настройки анимаций.
struct MotionSettings {
    var animationsEnabled: Bool
}

private struct MotionSettingsKey: EnvironmentKey {
    static let defaultValue = MotionSettings(animationsEnabled: true)
}

extension EnvironmentValues {
    var motionSettings: MotionSettings {
        get { self[MotionSettingsKey.self] }
        set { self[MotionSettingsKey.self] = newValue }
    }
}

/// Тактильный отклик. Уважает пользовательскую настройку «Вибрация».
enum Haptics {
    static func selection(enabled: Bool) {
        guard enabled else { return }
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }

    static func impact(enabled: Bool, style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        guard enabled else { return }
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred()
    }

    static func notify(enabled: Bool, type: UINotificationFeedbackGenerator.FeedbackType) {
        guard enabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }
}

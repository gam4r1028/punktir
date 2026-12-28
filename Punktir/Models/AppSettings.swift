import Foundation
import CoreLocation

enum AppearanceMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Системная"
        case .light: return "Светлая"
        case .dark: return "Тёмная"
        }
    }
}

enum SettingsTextSize: String, Codable, CaseIterable, Identifiable, Hashable {
    case system
    case large
    case extraLarge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Как в системе"
        case .large: return "Крупнее"
        case .extraLarge: return "Максимальный"
        }
    }
}

enum GPSAccuracyMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case best
    case tenMeters
    case hundredMeters

    var id: String { rawValue }

    var title: String {
        switch self {
        case .best: return "Наилучшая"
        case .tenMeters: return "До 10 метров"
        case .hundredMeters: return "До 100 метров"
        }
    }

    var desiredAccuracy: CLLocationAccuracy {
        switch self {
        case .best: return kCLLocationAccuracyBest
        case .tenMeters: return kCLLocationAccuracyNearestTenMeters
        case .hundredMeters: return kCLLocationAccuracyHundredMeters
        }
    }
}

enum GPSUpdateFrequency: String, Codable, CaseIterable, Identifiable, Hashable {
    case fiveSeconds
    case fifteenSeconds
    case thirtySeconds

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fiveSeconds: return "Каждые 5 секунд"
        case .fifteenSeconds: return "Каждые 15 секунд"
        case .thirtySeconds: return "Каждые 30 секунд"
        }
    }

    /// Минимальное расстояние между обновлениями; в энергосбережении увеличивается.
    var distanceFilter: CLLocationDistance {
        switch self {
        case .fiveSeconds: return 25
        case .fifteenSeconds: return 80
        case .thirtySeconds: return 180
        }
    }
}

enum LiveActivityEndBehavior: String, Codable, CaseIterable, Identifiable, Hashable {
    case immediate
    case afterFifteenMinutes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .immediate: return "Скрыть сразу"
        case .afterFifteenMinutes: return "Оставить на 15 минут"
        }
    }
}

enum MapLayerMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case standard
    case imagery
    case hybrid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Стандартная"
        case .imagery: return "Спутник"
        case .hybrid: return "Гибрид"
        }
    }
}

enum NavigatorApp: String, Codable, CaseIterable, Identifiable, Hashable {
    case apple
    case google

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apple: return "Apple Maps"
        case .google: return "Google Maps"
        }
    }
}

/// Настраиваемые уведомления. Все напоминания планируются локально через
/// UserNotifications; приложение не обещает работу в фоне сверх возможностей iOS.
struct NotificationPreferences: Codable, Hashable {
    var departureSoon: Bool = true
    var timeToLeave: Bool = true
    var stationArrival: Bool = true
    var transferArrival: Bool = true
    var nextTrainSoon: Bool = true
    var timeToReturn: Bool = true
    var returnSoon: Bool = true
    var checkTicket: Bool = true
    /// Минуты до обратного поезда, за которые стоит напомнить вернуться к вокзалу.
    var returnReminderMinutes: [Int] = [90, 45, 20]

    var sortedReturnReminderMinutes: [Int] {
        Array(Set(returnReminderMinutes.filter { $0 > 0 && $0 <= 360 })).sorted(by: >)
    }
}

struct AppSettings: Codable, Hashable {
    var appearance: AppearanceMode = .system
    var textSize: SettingsTextSize = .system
    var animationsEnabled: Bool = true
    var hapticsEnabled: Bool = true

    var defaultOriginStationID: String = "svetlogorsk"
    var defaultDestinationStationID: String = "gomel"
    var defaultBudget: Double = 300
    var minimumTransferMinutes: Int = 20
    var preferredReturnHour: Int = 18
    var preferredReturnMinute: Int = 40

    var gpsEnabled: Bool = true
    var backgroundTrackingEnabled: Bool = false
    var lowPowerGPS: Bool = false
    var gpsUpdateFrequency: GPSUpdateFrequency = .fifteenSeconds
    var gpsAccuracy: GPSAccuracyMode = .best

    var liveActivitiesEnabled: Bool = true
    var liveActivityAutoStart: Bool = true
    var liveActivityEndBehavior: LiveActivityEndBehavior = .afterFifteenMinutes

    var mapLayer: MapLayerMode = .standard
    var mapBuildings3D: Bool = true
    var mapEnabledCategories: Set<PlaceCategory> = [.mall, .gifts, .cafe, .restaurant, .park, .sight]
    var navigatorApp: NavigatorApp = .apple

    var onlineRefreshEnabled: Bool = true
    var refreshIntervalMinutes: Int = 30
    var cacheOnly: Bool = false

    var notificationsEnabled: Bool = true
    var notifications: NotificationPreferences = NotificationPreferences()

    static let `default` = AppSettings()
}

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
    /// Глобальный режим экономии заряда: реже GPS и фоновые задачи, реже
    /// обновления Live Activity, расписания и экранных таймеров.
    var batterySaverEnabled: Bool = false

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

    init() {}

    enum CodingKeys: String, CodingKey {
        case appearance, textSize, animationsEnabled, hapticsEnabled
        case defaultOriginStationID, defaultDestinationStationID, defaultBudget
        case minimumTransferMinutes, preferredReturnHour, preferredReturnMinute
        case gpsEnabled, backgroundTrackingEnabled, lowPowerGPS
        case gpsUpdateFrequency, gpsAccuracy, batterySaverEnabled
        case liveActivitiesEnabled, liveActivityAutoStart, liveActivityEndBehavior
        case mapLayer, mapBuildings3D, mapEnabledCategories, navigatorApp
        case onlineRefreshEnabled, refreshIntervalMinutes, cacheOnly
        case notificationsEnabled, notifications
    }

    /// Декодирование терпимо к старым `state.json` и резервным копиям: новые
    /// поля получают значения по умолчанию, а не ломают загрузку состояния.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appearance = try c.decodeIfPresent(AppearanceMode.self, forKey: .appearance) ?? .system
        textSize = try c.decodeIfPresent(SettingsTextSize.self, forKey: .textSize) ?? .system
        animationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .animationsEnabled) ?? true
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true

        defaultOriginStationID = try c.decodeIfPresent(String.self, forKey: .defaultOriginStationID) ?? "svetlogorsk"
        defaultDestinationStationID = try c.decodeIfPresent(String.self, forKey: .defaultDestinationStationID) ?? "gomel"
        defaultBudget = try c.decodeIfPresent(Double.self, forKey: .defaultBudget) ?? 300
        minimumTransferMinutes = try c.decodeIfPresent(Int.self, forKey: .minimumTransferMinutes) ?? 20
        preferredReturnHour = try c.decodeIfPresent(Int.self, forKey: .preferredReturnHour) ?? 18
        preferredReturnMinute = try c.decodeIfPresent(Int.self, forKey: .preferredReturnMinute) ?? 40

        gpsEnabled = try c.decodeIfPresent(Bool.self, forKey: .gpsEnabled) ?? true
        backgroundTrackingEnabled = try c.decodeIfPresent(Bool.self, forKey: .backgroundTrackingEnabled) ?? false
        lowPowerGPS = try c.decodeIfPresent(Bool.self, forKey: .lowPowerGPS) ?? false
        gpsUpdateFrequency = try c.decodeIfPresent(GPSUpdateFrequency.self, forKey: .gpsUpdateFrequency) ?? .fifteenSeconds
        gpsAccuracy = try c.decodeIfPresent(GPSAccuracyMode.self, forKey: .gpsAccuracy) ?? .best
        batterySaverEnabled = try c.decodeIfPresent(Bool.self, forKey: .batterySaverEnabled) ?? false

        liveActivitiesEnabled = try c.decodeIfPresent(Bool.self, forKey: .liveActivitiesEnabled) ?? true
        liveActivityAutoStart = try c.decodeIfPresent(Bool.self, forKey: .liveActivityAutoStart) ?? true
        liveActivityEndBehavior = try c.decodeIfPresent(LiveActivityEndBehavior.self, forKey: .liveActivityEndBehavior) ?? .afterFifteenMinutes

        mapLayer = try c.decodeIfPresent(MapLayerMode.self, forKey: .mapLayer) ?? .standard
        mapBuildings3D = try c.decodeIfPresent(Bool.self, forKey: .mapBuildings3D) ?? true
        mapEnabledCategories = try c.decodeIfPresent(Set<PlaceCategory>.self, forKey: .mapEnabledCategories)
            ?? [.mall, .gifts, .cafe, .restaurant, .park, .sight]
        navigatorApp = try c.decodeIfPresent(NavigatorApp.self, forKey: .navigatorApp) ?? .apple

        onlineRefreshEnabled = try c.decodeIfPresent(Bool.self, forKey: .onlineRefreshEnabled) ?? true
        refreshIntervalMinutes = try c.decodeIfPresent(Int.self, forKey: .refreshIntervalMinutes) ?? 30
        cacheOnly = try c.decodeIfPresent(Bool.self, forKey: .cacheOnly) ?? false

        notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
        notifications = try c.decodeIfPresent(NotificationPreferences.self, forKey: .notifications) ?? NotificationPreferences()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(appearance, forKey: .appearance)
        try c.encode(textSize, forKey: .textSize)
        try c.encode(animationsEnabled, forKey: .animationsEnabled)
        try c.encode(hapticsEnabled, forKey: .hapticsEnabled)

        try c.encode(defaultOriginStationID, forKey: .defaultOriginStationID)
        try c.encode(defaultDestinationStationID, forKey: .defaultDestinationStationID)
        try c.encode(defaultBudget, forKey: .defaultBudget)
        try c.encode(minimumTransferMinutes, forKey: .minimumTransferMinutes)
        try c.encode(preferredReturnHour, forKey: .preferredReturnHour)
        try c.encode(preferredReturnMinute, forKey: .preferredReturnMinute)

        try c.encode(gpsEnabled, forKey: .gpsEnabled)
        try c.encode(backgroundTrackingEnabled, forKey: .backgroundTrackingEnabled)
        try c.encode(lowPowerGPS, forKey: .lowPowerGPS)
        try c.encode(gpsUpdateFrequency, forKey: .gpsUpdateFrequency)
        try c.encode(gpsAccuracy, forKey: .gpsAccuracy)
        try c.encode(batterySaverEnabled, forKey: .batterySaverEnabled)

        try c.encode(liveActivitiesEnabled, forKey: .liveActivitiesEnabled)
        try c.encode(liveActivityAutoStart, forKey: .liveActivityAutoStart)
        try c.encode(liveActivityEndBehavior, forKey: .liveActivityEndBehavior)

        try c.encode(mapLayer, forKey: .mapLayer)
        try c.encode(mapBuildings3D, forKey: .mapBuildings3D)
        try c.encode(mapEnabledCategories, forKey: .mapEnabledCategories)
        try c.encode(navigatorApp, forKey: .navigatorApp)

        try c.encode(onlineRefreshEnabled, forKey: .onlineRefreshEnabled)
        try c.encode(refreshIntervalMinutes, forKey: .refreshIntervalMinutes)
        try c.encode(cacheOnly, forKey: .cacheOnly)

        try c.encode(notificationsEnabled, forKey: .notificationsEnabled)
        try c.encode(notifications, forKey: .notifications)
    }
}

extension AppSettings {
    /// Точность GPS с учётом режима экономии: «наилучшая» ограничивается
    /// десятью метрами, явно выбранные более грубые режимы сохраняются.
    var effectiveGPSAccuracy: CLLocationAccuracy {
        guard batterySaverEnabled else { return gpsAccuracy.desiredAccuracy }
        switch gpsAccuracy {
        case .best: return kCLLocationAccuracyNearestTenMeters
        case .tenMeters, .hundredMeters: return gpsAccuracy.desiredAccuracy
        }
    }

    /// Фильтр расстояния GPS с учётом локальной и глобальной экономии.
    var effectiveDistanceFilter: CLLocationDistance {
        let base = gpsUpdateFrequency.distanceFilter
        let lowPower = lowPowerGPS ? max(120, base * 2) : base
        return batterySaverEnabled ? max(200, lowPower * 2) : lowPower
    }

    var effectivePausesLocationUpdatesAutomatically: Bool {
        lowPowerGPS || batterySaverEnabled
    }

    /// В режиме экономии фоновое отслеживание приостанавливается, даже если
    /// переключатель был включён раньше.
    var effectiveBackgroundTrackingEnabled: Bool {
        backgroundTrackingEnabled && !batterySaverEnabled
    }

    var effectiveSignalWatchInterval: TimeInterval {
        batterySaverEnabled ? 15 : 5
    }

    var effectivePhaseWatcherInterval: TimeInterval {
        batterySaverEnabled ? 60 : 15
    }

    var effectiveLiveActivityResyncInterval: TimeInterval {
        batterySaverEnabled ? 30 * 60 : 10 * 60
    }

    var effectiveRefreshIntervalMinutes: Int {
        batterySaverEnabled ? max(60, refreshIntervalMinutes * 2) : max(5, refreshIntervalMinutes)
    }

    var effectiveUITickInterval: TimeInterval {
        batterySaverEnabled ? 5 : 1
    }
}

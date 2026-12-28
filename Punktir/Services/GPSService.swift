import Foundation
import CoreLocation
import Combine

struct GPSState: Equatable {
    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var location: CLLocation?
    var lastUpdate: Date?
    var isTracking: Bool = false
    var errorMessage: String?
    var signalLost: Bool = false

    var hasFix: Bool {
        guard let location, location.horizontalAccuracy >= 0 else { return false }
        return CLLocationManager.locationServicesEnabled()
    }

    var authorizationTitle: String {
        switch authorizationStatus {
        case .notDetermined: return "Разрешение не запрошено"
        case .restricted: return "Геолокация ограничена системой"
        case .denied: return "Доступ к геолокации запрещён"
        case .authorizedAlways: return "Разрешено всегда"
        case .authorizedWhenInUse: return "Разрешено при использовании"
        @unknown default: return "Неизвестный статус"
        }
    }

    var accuracyText: String? {
        guard let location, location.horizontalAccuracy >= 0 else { return nil }
        return "±\(Int(location.horizontalAccuracy.rounded())) м"
    }
}

/// Управляет CoreLocation: разрешениями, точностью, частотой обновлений,
/// фоновым режимом и честным отображением потери сигнала. Сервис не имитирует
/// координаты: если сигнала нет, `location` остаётся последней реальной точкой
/// или nil.
@MainActor
final class GPSService: NSObject, ObservableObject {
    @Published private(set) var state = GPSState()

    private let manager = CLLocationManager()
    private var settings = AppSettings()
    private var wantsTracking = false
    private var signalTimer: Timer?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 80
        manager.activityType = .otherNavigation
        manager.pausesLocationUpdatesAutomatically = false
        state.authorizationStatus = manager.authorizationStatus
    }

    // MARK: - Configuration

    func configure(settings: AppSettings, shouldTrack: Bool) {
        self.settings = settings
        self.wantsTracking = shouldTrack
        manager.desiredAccuracy = settings.effectiveGPSAccuracy
        manager.distanceFilter = settings.effectiveDistanceFilter
        manager.pausesLocationUpdatesAutomatically = settings.effectivePausesLocationUpdatesAutomatically
        // Период проверки сигнала зависит от режима экономии — перезапускаем таймер.
        signalTimer?.invalidate()
        signalTimer = nil
        applyBackgroundMode()

        guard settings.gpsEnabled, shouldTrack else {
            stopTracking()
            return
        }
        switch state.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            startTracking()
        default:
            break
        }
    }

    func requestWhenInUseAuthorization() {
        guard state.authorizationStatus == .notDetermined else { return }
        manager.requestWhenInUseAuthorization()
    }

    func requestAlwaysAuthorization() {
        switch state.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            manager.requestAlwaysAuthorization()
        default:
            break
        }
    }

    private func applyBackgroundMode() {
        let allowed = settings.effectiveBackgroundTrackingEnabled && state.authorizationStatus == .authorizedAlways
        manager.allowsBackgroundLocationUpdates = allowed
        manager.showsBackgroundLocationIndicator = allowed
    }

    // MARK: - Tracking

    func startTracking() {
        guard settings.gpsEnabled, wantsTracking else { return }
        guard state.authorizationStatus == .authorizedWhenInUse || state.authorizationStatus == .authorizedAlways else { return }
        if !state.isTracking {
            manager.startUpdatingLocation()
            state.isTracking = true
            state.errorMessage = nil
        }
        startSignalWatch()
    }

    func stopTracking() {
        if state.isTracking {
            manager.stopUpdatingLocation()
            state.isTracking = false
        }
        signalTimer?.invalidate()
        signalTimer = nil
        state.signalLost = false
    }

    private func startSignalWatch() {
        guard signalTimer == nil else { return }
        signalTimer = Timer.scheduledTimer(withTimeInterval: settings.effectiveSignalWatchInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkSignalFreshness()
            }
        }
    }

    private func checkSignalFreshness() {
        guard state.isTracking else { return }
        guard let last = state.lastUpdate else { return }
        let base: TimeInterval = settings.effectiveDistanceFilter > 100 ? 90 : 45
        let limit: TimeInterval = settings.batterySaverEnabled ? base * 2 : base
        state.signalLost = Date().timeIntervalSince(last) > limit
    }

    // MARK: - Delegate hops

    fileprivate func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        state.authorizationStatus = status
        applyBackgroundMode()
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            if settings.gpsEnabled, wantsTracking {
                startTracking()
                if settings.effectiveBackgroundTrackingEnabled, status == .authorizedWhenInUse {
                    manager.requestAlwaysAuthorization()
                }
            }
        case .denied, .restricted:
            stopTracking()
        default:
            break
        }
    }

    fileprivate func handleLocation(_ location: CLLocation) {
        guard location.horizontalAccuracy >= 0 else { return }
        // Слишком старые кэшированные точки не выдаём за текущее местоположение.
        guard abs(location.timestamp.timeIntervalSinceNow) < 90 else { return }
        state.location = location
        state.lastUpdate = Date()
        state.signalLost = false
        state.errorMessage = nil
    }

    fileprivate func handleFailure(_ message: String) {
        state.errorMessage = message
    }
}

extension GPSService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange(status)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor [weak self] in
            self?.handleLocation(last)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.handleFailure(message)
        }
    }
}

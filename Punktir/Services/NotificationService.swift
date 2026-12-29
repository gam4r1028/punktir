import Foundation
import UserNotifications

/// Обёртка над локальными уведомлениями. Планирует только будущие события и
/// всегда возвращает фактический статус разрешения, чтобы UI не обещал
/// уведомления, которые система не доставит.
@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let identifierPrefix = "punktir.trip."

    private let center: UNUserNotificationCenter
    var onOpenTrip: ((UUID) -> Void)?
    private(set) var scheduledCount = 0
    private(set) var schedulingError: String?

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        super.init()
        center.delegate = self
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void) {
        if let raw = response.notification.request.content.userInfo["tripID"] as? String,
           let id = UUID(uuidString: raw) {
            Task { @MainActor [weak self] in self?.onOpenTrip?(id) }
        }
        completionHandler()
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { (continuation: CheckedContinuation<UNAuthorizationStatus, Never>) in
            center.getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    func requestAuthorization() async -> UNAuthorizationStatus {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        return await authorizationStatus()
    }

    func cancelAllTripNotifications() async {
        let pending = await withCheckedContinuation { (continuation: CheckedContinuation<[UNNotificationRequest], Never>) in
            center.getPendingNotificationRequests { requests in
                continuation.resume(returning: requests)
            }
        }
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
        if !ids.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    /// - Parameters:
    ///   - requestPermission: запрашивать разрешение, только если пользователь явно
    ///     включил уведомления или подтвердил покупку билетов.
    /// - Returns: фактический статус после попытки планирования.
    @discardableResult
    func reschedule(
        planned: [PlannedNotification],
        enabled: Bool,
        requestPermission: Bool
    ) async -> UNAuthorizationStatus {
        await cancelAllTripNotifications()
        scheduledCount = 0
        schedulingError = nil
        var status = await authorizationStatus()
        if enabled, requestPermission, status == .notDetermined {
            status = await requestAuthorization()
        }
        guard enabled else { return status }
        guard status == .authorized || status == .provisional || status == .ephemeral else { return status }

        let now = Date()
        for item in planned.filter({ $0.date.timeIntervalSince(now) > 1 }).prefix(64) {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.userInfo = ["kind": item.kind.rawValue, "tripID": item.tripID?.uuidString ?? ""]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, item.date.timeIntervalSince(now)), repeats: false)
            let request = UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
            do {
                try await center.add(request)
                scheduledCount += 1
            } catch {
                schedulingError = "Не удалось сохранить часть напоминаний. Проверьте разрешения в настройках."
            }
        }
        return status
    }
}

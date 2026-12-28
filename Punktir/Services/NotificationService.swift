import Foundation
import UserNotifications

/// Обёртка над локальными уведомлениями. Планирует только будущие события и
/// всегда возвращает фактический статус разрешения, чтобы UI не обещал
/// уведомления, которые система не доставит.
@MainActor
final class NotificationService {
    nonisolated static let identifierPrefix = "punktir.trip."

    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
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
        var status = await authorizationStatus()
        if enabled, requestPermission, status == .notDetermined {
            status = await requestAuthorization()
        }
        guard enabled else { return status }
        guard status == .authorized || status == .provisional || status == .ephemeral else { return status }

        let now = Date()
        for item in planned where item.date.timeIntervalSince(now) > 1 {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.userInfo = ["kind": item.kind.rawValue]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, item.date.timeIntervalSince(now)), repeats: false)
            let request = UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
            try? await center.add(request)
        }
        return status
    }
}

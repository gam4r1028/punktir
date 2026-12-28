import SwiftUI
import UserNotifications

/// Настройки локальных напоминаний: системное разрешение, переключатели
/// типов событий, минуты возвращения и честный предпросмотр будущих
/// уведомлений. Приложение не показывает уведомления, которые не запланированы.
struct NotificationsSettingsSection: View {
    let onDenied: () -> Void

    @EnvironmentObject private var appState: AppState

    @State private var isRequesting = false
    @State private var isRescheduling = false
    @State private var actionMessage: String?
    @State private var actionIsWarning = false

    private let baseReturnMinuteOptions = [120, 90, 60, 45, 30, 20, 15, 10]

    private var returnMinuteOptions: [Int] {
        let merged = Set(baseReturnMinuteOptions + appState.settings.notifications.returnReminderMinutes)
        return merged.filter { $0 > 0 && $0 <= 360 }.sorted(by: >)
    }

    private var notificationStatus: UNAuthorizationStatus {
        appState.notificationStatus
    }

    private var isAuthorized: Bool {
        notificationStatus == .authorized || notificationStatus == .provisional || notificationStatus == .ephemeral
    }

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Уведомления",
                    subtitle: "Локальные напоминания о поездке; сервер не используется",
                    icon: "bell.badge.fill"
                )

                VStack(spacing: 8) {
                    DetailRow(
                        title: "Разрешение системы",
                        value: statusTitle(notificationStatus),
                        icon: "checkmark.shield.fill"
                    )
                    DetailRow(
                        title: "Запланировано напоминаний",
                        value: "\(appState.plannedNotificationsCount)",
                        icon: "clock.badge.checkmark"
                    )
                }

                statusNotice

                HStack(spacing: 10) {
                    Button {
                        requestPermission()
                    } label: {
                        HStack(spacing: 7) {
                            if isRequesting {
                                ProgressView()
                                    .tint(Theme.accent)
                            } else {
                                Image(systemName: "bell.badge.fill")
                            }
                            Text("Запросить разрешение")
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .disabled(isRequesting || notificationStatus != .notDetermined)
                    .accessibilityIdentifier("settings.requestNotifications")

                    Button {
                        reschedule()
                    } label: {
                        HStack(spacing: 7) {
                            if isRescheduling {
                                ProgressView()
                                    .tint(Theme.accent)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text("Перепланировать")
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .disabled(isRescheduling)
                    .accessibilityIdentifier("settings.rescheduleNotifications")
                }

                if let actionMessage {
                    NoticeBanner(
                        text: actionMessage,
                        icon: actionIsWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                        tint: actionIsWarning ? Theme.warning : Theme.positive
                    )
                }

                ToggleRow(
                    title: "Напоминания о поездке",
                    subtitle: "Выключение снимает все запланированные уведомления приложения, не меняя разрешение системы.",
                    icon: "bell.fill",
                    isOn: settingsBinding(\.notificationsEnabled, in: appState)
                )
                .accessibilityIdentifier("settings.notificationsEnabled")

                Text("Какие события напоминать")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)

                VStack(spacing: 10) {
                    preferenceToggle("Скоро отправление", icon: "tram.fill", keyPath: \.departureSoon, id: "departureSoon")
                    preferenceToggle("Выход на вокзал", icon: "figure.walk", keyPath: \.timeToLeave, id: "timeToLeave")
                    preferenceToggle("Прибытие на станцию", icon: "mappin.and.ellipse", keyPath: \.stationArrival, id: "stationArrival")
                    preferenceToggle("Прибытие на пересадку", icon: "arrow.triangle.swap", keyPath: \.transferArrival, id: "transferArrival")
                    preferenceToggle("Следующий поезд", icon: "clock.arrow.circlepath", keyPath: \.nextTrainSoon, id: "nextTrainSoon")
                    preferenceToggle("Пора возвращаться", icon: "arrow.uturn.backward.circle.fill", keyPath: \.timeToReturn, id: "timeToReturn")
                    preferenceToggle("Скоро обратный поезд", icon: "house.fill", keyPath: \.returnSoon, id: "returnSoon")
                    preferenceToggle("Проверка билетов", icon: "ticket.fill", keyPath: \.checkTicket, id: "checkTicket")
                }
                .disabled(!appState.settings.notificationsEnabled)
                .opacity(appState.settings.notificationsEnabled ? 1 : 0.6)

                HairlineDivider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Напоминать о возвращении на вокзал")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("За сколько минут до обратного поезда предупредить. Можно выбрать несколько вариантов.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    FlowLayout(spacing: 8) {
                        ForEach(returnMinuteOptions, id: \.self) { minutes in
                            let selected = appState.settings.notifications.returnReminderMinutes.contains(minutes)
                            FilterChip(title: "\(minutes) мин", icon: "clock", isSelected: selected, tint: Theme.violet) {
                                toggleReturnMinute(minutes)
                            }
                            .disabled(!appState.settings.notificationsEnabled)
                            .accessibilityIdentifier("settings.returnReminder.\(minutes)")
                        }
                    }
                    if appState.settings.notifications.notificationsReturnEmpty {
                        Text("Ни один вариант не выбран — напоминания о возвращении на вокзал планироваться не будут.")
                            .font(.caption2)
                            .foregroundStyle(Theme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .background(Theme.surfaceMuted.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                previewBlock

                Text("Напоминания планируются локально через UserNotifications и только для будущих событий выбранного маршрута после подтверждения покупки билетов. Если разрешение не выдано или поездка не сопровождается, приложение не обещает доставку. В фоне iOS может задерживать уведомления.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Status

    @ViewBuilder
    private var statusNotice: some View {
        switch notificationStatus {
        case .notDetermined:
            NoticeBanner(
                text: "Разрешение ещё не запрашивалось. Нажмите «Запросить разрешение» — iOS покажет системный запрос.",
                icon: "bell.badge",
                tint: Theme.accent
            )
        case .denied:
            NoticeBanner(
                text: "Уведомления запрещены в системных настройках. Приложение не может показать системный запрос повторно — разрешите их вручную.",
                icon: "bell.slash.fill",
                tint: Theme.danger,
                actionTitle: "Подробнее",
                action: onDenied
            )
        case .authorized, .provisional, .ephemeral:
            NoticeBanner(
                text: isAuthorized
                    ? "Система разрешила уведомления. Запланированные напоминания появятся в предпросмотре ниже."
                    : "Уведомления ограничены системой.",
                icon: "checkmark.circle.fill",
                tint: Theme.positive
            )
        @unknown default:
            NoticeBanner(
                text: "Неизвестный статус разрешения уведомлений. Проверьте настройки iOS.",
                icon: "questionmark.circle.fill",
                tint: Theme.warning
            )
        }
    }

    // MARK: - Preferences

    private func preferenceBinding(_ keyPath: WritableKeyPath<NotificationPreferences, Bool>) -> Binding<Bool> {
        Binding(
            get: { appState.settings.notifications[keyPath: keyPath] },
            set: { newValue in
                appState.settings.notifications[keyPath: keyPath] = newValue
                Haptics.selection(enabled: appState.settings.hapticsEnabled)
            }
        )
    }

    private func preferenceToggle(_ title: String, icon: String, keyPath: WritableKeyPath<NotificationPreferences, Bool>, id: String) -> some View {
        ToggleRow(
            title: title,
            icon: icon,
            isOn: preferenceBinding(keyPath)
        )
        .accessibilityIdentifier("settings.notification.\(id)")
    }

    private func toggleReturnMinute(_ minutes: Int) {
        var set = Set(appState.settings.notifications.returnReminderMinutes)
        if set.contains(minutes) {
            set.remove(minutes)
        } else {
            set.insert(minutes)
        }
        appState.settings.notifications.returnReminderMinutes = set.filter { $0 > 0 && $0 <= 360 }.sorted(by: >)
        Haptics.selection(enabled: appState.settings.hapticsEnabled)
    }

    // MARK: - Preview

    private var previewBlock: some View {
        let preview = appState.plannedNotificationPreview()
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Предпросмотр будущих напоминаний")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 6)
                Text("\(preview.count)")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.accent.opacity(0.12), in: Capsule())
            }

            if preview.isEmpty {
                Text(emptyPreviewText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Показаны только будущие события. Время — Europe/Minsk (UTC+3).")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                ForEach(Array(preview.prefix(12).indices), id: \.self) { index in
                    let item = preview[index]
                    HStack(alignment: .top, spacing: 10) {
                        IconBadge(systemName: icon(for: item.kind), tint: Theme.violet, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(item.body)
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Text(DateFormatters.dateTime.string(from: item.date))
                            .font(.system(.caption2, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("settings.notificationPreview.\(index)")
                    if index < min(preview.count, 12) - 1 {
                        HairlineDivider()
                    }
                }
                if preview.count > 12 {
                    Text("И ещё \(preview.count - 12) напоминаний — они также будут запланированы при разрешённых уведомлениях.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .background(Theme.surfaceMuted.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var emptyPreviewText: String {
        guard let trip = appState.activeTrip else {
            return "Нет активной поездки — напоминания появятся после создания поездки, выбора маршрута и подтверждения билетов."
        }
        guard trip.selectedRoute != nil else {
            return "Маршрут ещё не выбран. Выберите вариант «туда и обратно» на вкладке «Маршрут», и здесь появится список будущих напоминаний."
        }
        guard trip.ticketPurchased else {
            return "Билеты ещё не подтверждены. Напоминания начнут планироваться после подтверждения покупки билетов."
        }
        if !appState.settings.notificationsEnabled {
            return "Напоминания выключены переключателем выше. Включите их, чтобы планировать уведомления."
        }
        return "Для выбранного маршрута нет будущих событий: поездка завершена или все её даты уже прошли. Напоминания планируются только для будущих событий."
    }

    private func icon(for kind: NotificationKind) -> String {
        switch kind {
        case .checkTicket: return "ticket.fill"
        case .timeToLeave: return "figure.walk"
        case .departureSoon: return "tram.fill"
        case .stationBoarding: return "figure.walk.circle.fill"
        case .stationArrival: return "mappin.and.ellipse"
        case .transferArrival: return "arrow.triangle.swap"
        case .nextTrainSoon: return "clock.arrow.circlepath"
        case .returnReminder: return "arrow.uturn.backward.circle.fill"
        case .returnSoon: return "house.fill"
        }
    }

    // MARK: - Actions

    private func requestPermission() {
        guard !isRequesting else { return }
        isRequesting = true
        actionMessage = nil
        Task {
            await appState.requestNotificationPermission()
            isRequesting = false
            let status = appState.notificationStatus
            if status == .denied {
                actionMessage = "Разрешение не выдано. Включить уведомления можно только в системных настройках iOS."
                actionIsWarning = true
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
                onDenied()
            } else if status == .authorized || status == .provisional || status == .ephemeral {
                actionMessage = "Уведомления разрешены. Запланировано напоминаний: \(appState.plannedNotificationsCount)."
                actionIsWarning = false
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
            } else if status == .notDetermined {
                actionMessage = "Системный запрос не завершён. Попробуйте ещё раз, когда приложение станет активным."
                actionIsWarning = true
            } else {
                actionMessage = "Уведомления ограничены системой (\(statusTitle(status)))."
                actionIsWarning = true
            }
        }
    }

    private func reschedule() {
        guard !isRescheduling else { return }
        isRescheduling = true
        actionMessage = nil
        Task {
            await appState.scheduleNotifications(requestPermission: false)
            isRescheduling = false
            let status = appState.notificationStatus
            if !appState.settings.notificationsEnabled {
                actionMessage = "Напоминания выключены: запланированные уведомления сняты."
                actionIsWarning = true
            } else if isAuthorized {
                actionMessage = "Расписание напоминаний обновлено: запланировано \(appState.plannedNotificationsCount)."
                actionIsWarning = false
            } else if status == .denied {
                actionMessage = "Система запрещает уведомления — запланировать напоминания нельзя, пока вы не разрешите их в настройках iOS."
                actionIsWarning = true
            } else {
                actionMessage = "Разрешение ещё не выдано — напоминания не запланированы. Нажмите «Запросить разрешение»."
                actionIsWarning = true
            }
        }
    }

    private func statusTitle(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: return "Не запрашивалось"
        case .denied: return "Запрещено"
        case .authorized: return "Разрешено"
        case .provisional: return "Временно разрешено"
        case .ephemeral: return "Эфемерное разрешение"
        @unknown default: return "Неизвестно"
        }
    }
}

private extension NotificationPreferences {
    var notificationsReturnEmpty: Bool {
        sortedReturnReminderMinutes.isEmpty
    }
}

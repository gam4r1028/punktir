import SwiftUI

/// Настройки расписания и прозрачность его происхождения: статус, метод,
/// покрытие, онлайн-обновление через pass.rw.by, сброс к встроенному снимку
/// и история попыток. Кэш и ручной снимок никогда не называются live.
struct ScheduleSettingsSection: View {
    let onReset: () -> Void

    @EnvironmentObject private var appState: AppState

    @State private var isRefreshing = false

    private let baseIntervals = [10, 15, 30, 60, 120, 240]

    private var intervalOptions: [Int] {
        Set(baseIntervals + [appState.settings.refreshIntervalMinutes]).sorted()
    }

    private var isOnlineAvailable: Bool {
        appState.settings.onlineRefreshEnabled && !appState.settings.cacheOnly
    }

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Расписание БелЖД",
                    subtitle: "Источник, актуальность и загрузка с pass.rw.by",
                    icon: "tram.fill"
                )

                HStack(alignment: .top, spacing: 10) {
                    DataStatusBadge(status: appState.schedule.status)
                    Spacer(minLength: 6)
                    Text(appState.schedule.status.detail)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(appState.schedule.note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 8) {
                    DetailRow(title: "Источник", value: appState.schedule.source, icon: "building.columns.fill")
                    DetailRow(title: "Способ получения", value: appState.schedule.method.title, icon: appState.schedule.method == .web ? "globe" : "shippingbox.fill")
                    DetailRow(title: "Получено", value: DateFormatters.full.string(from: appState.schedule.fetchedAt), icon: "clock.fill")
                    DetailRow(title: "Сегментов", value: "\(appState.schedule.segments.count)", icon: "list.bullet")
                    DetailRow(title: "Пар «станция — станция»", value: "\(appState.schedule.pairs.count)", icon: "arrow.left.arrow.right")
                    DetailRow(title: "Покрытые дни", value: appState.schedule.coveredDays.isEmpty ? "Нет данных" : appState.schedule.coveredDays.joined(separator: ", "), icon: "calendar")
                    DetailRow(title: "Адрес источника", value: appState.schedule.sourceURL, icon: "link")
                }

                if appState.isRefreshingSchedule || isRefreshing {
                    LoadingCard(text: "Открываем pass.rw.by во встроенном браузере и читаем готовое расписание…")
                        .accessibilityIdentifier("settings.refreshProgress")
                }

                if let banner = appState.refreshBanner {
                    NoticeBanner(text: banner, icon: "checkmark.circle.fill", tint: Theme.positive)
                }
                if let error = appState.scheduleRefreshError {
                    NoticeBanner(text: error, icon: "exclamationmark.triangle.fill", tint: Theme.danger)
                }
                if !isOnlineAvailable {
                    NoticeBanner(
                        text: appState.settings.cacheOnly
                            ? "Включён режим «только кэш»: приложение использует сохранённый снимок и не обращается к pass.rw.by."
                            : "Онлайн-обновление выключено: доступен только сохранённый или встроенный снимок расписания.",
                        icon: "wifi.slash",
                        tint: Theme.warning
                    )
                }

                HairlineDivider()

                ToggleRow(
                    title: "Онлайн-обновление",
                    subtitle: "Периодически открывать pass.rw.by во встроенном WKWebView и объединять свежие сегменты с текущим снимком.",
                    icon: "arrow.triangle.2.circlepath",
                    isOn: settingsBinding(\.onlineRefreshEnabled, in: appState)
                )
                .accessibilityIdentifier("settings.onlineRefresh")

                ToggleRow(
                    title: "Только кэш",
                    subtitle: "Не обращаться к сайту даже вручную и при автоматическом обновлении. Полезно в роуминге и без сети.",
                    icon: "internaldrive.fill",
                    isOn: settingsBinding(\.cacheOnly, in: appState)
                )
                .disabled(!appState.settings.onlineRefreshEnabled)
                .accessibilityIdentifier("settings.cacheOnly")

                HStack(spacing: 10) {
                    Label("Интервал автообновления", systemImage: "timer")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    Picker("Интервал автообновления", selection: settingsBinding(\.refreshIntervalMinutes, in: appState)) {
                        ForEach(intervalOptions, id: \.self) { minutes in
                            Text(minutes < 60 ? "\(minutes) мин" : minutes % 60 == 0 ? "\(minutes / 60) ч" : "\(minutes / 60) ч \(minutes % 60) мин").tag(minutes)
                        }
                    }
                    .labelsHidden()
                    .tint(Theme.accent)
                    .disabled(!isOnlineAvailable)
                    .accessibilityIdentifier("settings.refreshInterval")
                }

                HStack(spacing: 10) {
                    Button {
                        refresh()
                    } label: {
                        HStack(spacing: 8) {
                            if appState.isRefreshingSchedule || isRefreshing {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text(appState.isRefreshingSchedule || isRefreshing ? "Обновляем…" : "Обновить сейчас")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .disabled(appState.isRefreshingSchedule || isRefreshing || !isOnlineAvailable)
                    .accessibilityIdentifier("settings.refreshSchedule")

                    Button(role: .destructive) {
                        onReset()
                    } label: {
                        Label("Сбросить", systemImage: "arrow.counterclockwise.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("settings.resetSchedule")
                }

                Text("Встроенный снимок собран вручную из страниц pass.rw.by для сценария поездки и не является live-данными. При онлайн-обновлении приложение открывает официальные страницы во встроенном WKWebView и разбирает уже отрисованный DOM. Если сайт требует проверку браузера или CAPTCHA, приложение не обходит её и не подделывает токены: обновление завершается честной ошибкой, а прежний снимок остаётся с пометкой «кэш» или «ручной снимок». Автообновление в фоне ограничено iOS: таймер работает, пока приложение запущено.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                if !appState.updateHistory.isEmpty {
                    HairlineDivider()
                    Text("История обновлений")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Последние попытки: сколько пар станций удалось загрузить, изменения цен и сегментов, сообщения об ошибках.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(appState.updateHistory.prefix(10).indices), id: \.self) { index in
                        historyRow(record: appState.updateHistory[index], index: index)
                        if index < min(appState.updateHistory.count, 10) - 1 {
                            HairlineDivider()
                        }
                    }
                    if appState.updateHistory.count > 10 {
                        Text("Показаны 10 последних записей из \(appState.updateHistory.count).")
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                    }
                } else {
                    Text("История обновлений пока пуста: онлайн-обновление ещё не запускалось или кэш был сброшен.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func historyRow(record: ScheduleUpdateRecord, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                DataStatusBadge(status: record.status, compact: true)
                Text(DateFormatters.history.string(from: record.date))
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
                Spacer(minLength: 4)
                Text(record.method.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            FlowLayout(spacing: 6) {
                TagPill(text: "Пар: \(record.succeededPairs)/\(record.attemptedPairs)", icon: "arrow.left.arrow.right", tint: record.failedPairs > 0 ? Theme.warning : Theme.positive)
                if record.failedPairs > 0 {
                    TagPill(text: "Ошибок: \(record.failedPairs)", icon: "exclamationmark.triangle.fill", tint: Theme.danger)
                }
                if !record.priceChanges.isEmpty {
                    TagPill(text: "Цены изменились: \(record.priceChanges.count)", icon: "tag.fill", tint: Theme.warning)
                }
                if record.scheduleChangedSegments > 0 {
                    TagPill(text: "Сегментов изменено: \(record.scheduleChangedSegments)", icon: "arrow.triangle.2.circlepath", tint: Theme.accent)
                }
            }
            if !record.message.isEmpty {
                Text(record.message)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !record.priceChanges.isEmpty {
                ForEach(Array(record.priceChanges.prefix(4).indices), id: \.self) { priceIndex in
                    let change = record.priceChanges[priceIndex]
                    Text("№\(change.trainNumber) \(change.routeDescription): \(change.oldPrice.map { Money.format($0) } ?? "нет цены") → \(change.newPrice.map { Money.format($0) } ?? "нет цены")")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.history.\(index)")
    }

    private func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Haptics.impact(enabled: appState.settings.hapticsEnabled, style: .light)
        Task {
            await appState.refreshActiveSchedule(userInitiated: true)
            isRefreshing = false
        }
    }
}

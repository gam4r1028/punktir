import SwiftUI
import CoreLocation

/// Подтверждения в настройках. Один enum и один `.alert(item:)`, чтобы
/// предупреждения не перекрывали друг друга.
enum SettingsAlert: Identifiable {
    case resetSchedule
    case resetAll
    case deleteStation(Station)
    case importBackup(URL)
    case notificationDenied

    var id: String {
        switch self {
        case .resetSchedule: return "resetSchedule"
        case .resetAll: return "resetAll"
        case .deleteStation(let station): return "deleteStation-\(station.id)"
        case .importBackup(let url): return "importBackup-\(url.lastPathComponent)"
        case .notificationDenied: return "notificationDenied"
        }
    }
}

/// Настройки приложения. Открываются листом из вкладок «Маршрут», «Карта» и
/// «Компаньон», поэтому содержат собственный NavigationStack и кнопку
/// «Готово». Все переключатели применяются сразу и сохраняются в state.json.
struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var activeAlert: SettingsAlert?
    @State private var stationEditorTarget: StationEditorTarget?
    @State private var backupNotice: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let backupNotice {
                        NoticeBanner(
                            text: backupNotice,
                            icon: backupNotice.hasPrefix("Не удалось") ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                            tint: backupNotice.hasPrefix("Не удалось") ? Theme.danger : Theme.positive,
                            actionTitle: "Скрыть",
                            action: { self.backupNotice = nil }
                        )
                        .accessibilityIdentifier("settings.backupNotice")
                    }

                    AppearanceSettingsSection()
                    DisclosureGroup("Уведомления и экран блокировки") {
                        NotificationsSettingsSection { activeAlert = .notificationDenied }
                        LiveActivitySettingsSection()
                    }
                    DisclosureGroup("Геолокация и карта") {
                        GPSSettingsSection()
                        MapSettingsSection()
                    }
                    DisclosureGroup("Параметры поездок") {
                        TripDefaultsSettingsSection()
                        BatterySettingsSection()
                    }
                    DisclosureGroup("Данные и сохранение") {
                        ScheduleSettingsSection { activeAlert = .resetSchedule }
                        StationsSettingsSection(
                            onAdd: { stationEditorTarget = StationEditorTarget(station: nil) },
                            onEdit: { station in stationEditorTarget = StationEditorTarget(station: station) },
                            onShowOnMap: { station in showOnMap(station) },
                            onDelete: { station in activeAlert = .deleteStation(station) }
                        )
                        BackupSettingsSection(
                            onImport: { url in activeAlert = .importBackup(url) },
                            onResetAll: { activeAlert = .resetAll }
                        )
                    }
                    DisclosureGroup("О Пунктире") { AboutSettingsSection() }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 32)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("settings.done")
                }
            }
            .sheet(item: $stationEditorTarget) { target in
                StationEditorSheet(station: target.station)
                    .environmentObject(appState)
            }
            .alert(item: $activeAlert) { alert in
                makeAlert(alert)
            }
            .task {
                await appState.refreshNotificationStatus()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Alerts

    private func makeAlert(_ alert: SettingsAlert) -> Alert {
        switch alert {
        case .resetSchedule:
            return Alert(
                title: Text("Сбросить расписание?"),
                message: Text("Сохранённый снимок, кэш и история обновлений будут заменены встроенным ручным снимком расписания. Поездки, выбранные маршруты и бюджет не изменятся. Перед покупкой билетов проверьте расписание на pass.rw.by."),
                primaryButton: .destructive(Text("Сбросить")) {
                    appState.clearScheduleCache()
                    Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .warning)
                },
                secondaryButton: .cancel(Text("Отмена"))
            )
        case .resetAll:
            return Alert(
                title: Text("Удалить все данные?"),
                message: Text("Будут удалены все поездки, расходы, подарки, списки сборов, дневник с фотографиями, пользовательские станции, настройки, кэш расписания и запланированные уведомления. Приложение вернётся к приветственному экрану. Это действие нельзя отменить."),
                primaryButton: .destructive(Text("Удалить всё")) {
                    appState.resetAllData()
                    Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .warning)
                    dismiss()
                },
                secondaryButton: .cancel(Text("Отмена"))
            )
        case .deleteStation(let station):
            return Alert(
                title: Text("Удалить станцию?"),
                message: Text("Станция «\(station.name)» будет удалена из пользовательского списка. Если она используется в поездке или в сохранённом расписании, удаление не выполнится."),
                primaryButton: .destructive(Text("Удалить")) {
                    let removed = appState.deleteCustomStation(id: station.id)
                    if removed {
                        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
                    }
                },
                secondaryButton: .cancel(Text("Отмена"))
            )
        case .importBackup(let url):
            return Alert(
                title: Text("Импортировать резервную копию?"),
                message: Text("Текущие поездки, настройки, расписание, история обновлений и пользовательские станции будут заменены данными из файла «\(url.lastPathComponent)». Фотографии дневника в файл не входят: записи сохранят только имена файлов, поэтому снимки на этом устройстве могут не отобразиться. Продолжить?"),
                primaryButton: .destructive(Text("Импортировать")) {
                    importBackup(from: url)
                },
                secondaryButton: .cancel(Text("Отмена"))
            )
        case .notificationDenied:
            return Alert(
                title: Text("Уведомления запрещены"),
                message: Text("Чтобы получать напоминания о поездке, разрешите уведомления для «Пунктира» в системных настройках iOS. Приложение не может запрашивать разрешение повторно после отказа."),
                primaryButton: .default(Text("Открыть настройки")) {
                    appState.openSystemSettings()
                },
                secondaryButton: .cancel(Text("Позже"))
            )
        }
    }

    private func importBackup(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: url)
            if let error = appState.importBackup(data: data) {
                backupNotice = "Не удалось импортировать копию: \(error)"
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            } else {
                backupNotice = "Резервная копия импортирована: поездок \(appState.trips.count). Фотографии дневника в файл не входят и могли не восстановиться."
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
            }
        } catch {
            backupNotice = "Не удалось прочитать файл: \(error.localizedDescription)"
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
        }
    }

    private func showOnMap(_ station: Station) {
        guard appState.activeTrip != nil else { return }
        appState.mapTargetStationID = station.id
        appState.selectedTab = .map
        dismiss()
    }
}

// MARK: - Shared binding helper

extension View {
    /// Привязка к вложенному полю AppSettings с немедленным сохранением.
    func settingsBinding<T>(_ keyPath: WritableKeyPath<AppSettings, T>, in appState: AppState) -> Binding<T> {
        Binding(
            get: { appState.settings[keyPath: keyPath] },
            set: { appState.settings[keyPath: keyPath] = $0 }
        )
    }
}

// MARK: - Appearance

struct AppearanceSettingsSection: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Внешний вид", subtitle: "Тема, размер текста, анимации и тактильный отклик", icon: "paintbrush.fill")

                Text("Тема оформления")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                FlowLayout(spacing: 8) {
                    ForEach(AppearanceMode.allCases) { mode in
                        FilterChip(title: mode.title, icon: appearanceIcon(mode), isSelected: appState.settings.appearance == mode) {
                            appState.settings.appearance = mode
                            Haptics.selection(enabled: appState.settings.hapticsEnabled)
                        }
                        .accessibilityIdentifier("settings.appearance.\(mode.rawValue)")
                    }
                }

                Text("Размер текста")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                FlowLayout(spacing: 8) {
                    ForEach(SettingsTextSize.allCases) { size in
                        FilterChip(title: size.title, icon: textSizeIcon(size), isSelected: appState.settings.textSize == size) {
                            appState.settings.textSize = size
                            Haptics.selection(enabled: appState.settings.hapticsEnabled)
                        }
                        .accessibilityIdentifier("settings.textSize.\(size.rawValue)")
                    }
                }

                HairlineDivider()

                ToggleRow(
                    title: "Анимации",
                    subtitle: "Плавные появления карточек и переключение вкладок. При включённом «Уменьшении движения» анимации отключаются системой.",
                    icon: "sparkles",
                    isOn: settingsBinding(\.animationsEnabled, in: appState)
                )
                .accessibilityIdentifier("settings.animations")

                ToggleRow(
                    title: "Тактильный отклик",
                    subtitle: "Короткая вибрация при выборе, сохранении и предупреждениях.",
                    icon: "iphone.radiowaves.left.and.right",
                    isOn: settingsBinding(\.hapticsEnabled, in: appState)
                )
                .accessibilityIdentifier("settings.haptics")

                Text("«Как в системе» следует системному Dynamic Type. Выбор «Крупнее» или «Максимальный» дополнительно увеличивает текст внутри приложения. Тема «Системная» повторяет светлое или тёмное оформление iOS.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func appearanceIcon(_ mode: AppearanceMode) -> String {
        switch mode {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    private func textSizeIcon(_ size: SettingsTextSize) -> String {
        switch size {
        case .system: return "textformat.size"
        case .large: return "plus.magnifyingglass"
        case .extraLarge: return "textformat.size.larger"
        }
    }
}

// MARK: - Trip defaults

struct TripDefaultsSettingsSection: View {
    @EnvironmentObject private var appState: AppState

    @State private var originID = ""
    @State private var destinationID = ""
    @State private var budgetText = "300"
    @State private var minimumTransfer = 20
    @State private var returnHour = 18
    @State private var returnMinute = 40
    @State private var didLoad = false
    @State private var message: String?
    @State private var messageIsError = false

    private let transferOptions = Array(stride(from: 10, through: 90, by: 5))
    private let baseMinuteOptions = Array(stride(from: 0, through: 55, by: 5))

    private var minuteOptions: [Int] {
        let set = Set(baseMinuteOptions + [returnMinute])
        return set.sorted()
    }

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Параметры новых поездок",
                    subtitle: "Значения по умолчанию для формы создания поездки",
                    icon: "slider.horizontal.3"
                )

                stationPicker(title: "Станция отправления по умолчанию", selection: $originID, identifier: "settings.defaultOrigin")
                stationPicker(title: "Станция назначения по умолчанию", selection: $destinationID, identifier: "settings.defaultDestination")

                AppNumberField(
                    title: "Бюджет по умолчанию",
                    placeholder: "300",
                    text: $budgetText,
                    icon: "banknote.fill",
                    suffix: "BYN"
                )
                .accessibilityIdentifier("settings.defaultBudget")

                HStack(spacing: 10) {
                    Button {
                        save()
                    } label: {
                        Label("Сохранить параметры", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("settings.saveTripDefaults")

                    Button {
                        applyBudgetToActiveTrip()
                    } label: {
                        Label("Бюджет в активную", systemImage: "arrow.down.to.line.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .disabled(appState.activeTrip == nil)
                    .accessibilityIdentifier("settings.applyBudget")
                }

                if let message {
                    NoticeBanner(
                        text: message,
                        icon: messageIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                        tint: messageIsError ? Theme.warning : Theme.positive
                    )
                }

                HairlineDivider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Минимальный запас на пересадку")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Варианты с более короткой пересадкой не предлагаются")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 8)
                    Stepper("", value: $minimumTransfer, in: 10...90, step: 5)
                        .labelsHidden()
                    Text("\(minimumTransfer) мин")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.accent)
                        .monospacedDigit()
                        .frame(minWidth: 58, alignment: .trailing)
                }
                .accessibilityIdentifier("settings.minimumTransfer")

                VStack(alignment: .leading, spacing: 6) {
                    Text("Ориентир возвращения домой")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Время, к которому удобно вернуться. Влияет на сортировку и подсказки, но не отсекает поезда.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Picker("Часы", selection: $returnHour) {
                            ForEach(0..<24, id: \.self) { hour in
                                Text(String(format: "%02d", hour)).tag(hour)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.accent)
                        .accessibilityIdentifier("settings.returnHour")
                        Text(":")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Theme.textSecondary)
                        Picker("Минуты", selection: $returnMinute) {
                            ForEach(minuteOptions, id: \.self) { minute in
                                Text(String(format: "%02d", minute)).tag(minute)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.accent)
                        .accessibilityIdentifier("settings.returnMinute")
                        Spacer(minLength: 0)
                        Text(String(format: "%02d:%02d", returnHour, returnMinute))
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .monospacedDigit()
                    }
                }

                Text("Сохранённые здесь параметры применяются к новым поездкам. Уже созданные поездки не меняются; кнопка «Бюджет в активную» меняет только бюджет активной поездки, не затрагивая маршрут и напоминания.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            if !didLoad {
                load(from: appState.settings)
                didLoad = true
            }
        }
        .onChange(of: appState.settings) { _, newValue in
            load(from: newValue)
        }
    }

    private func stationPicker(title: String, selection: Binding<String>, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            Picker(title, selection: selection) {
                ForEach(appState.allStations) { station in
                    Text("\(station.name) · код \(station.expressCode)").tag(station.id)
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            }
            .accessibilityIdentifier(identifier)
        }
    }

    private func load(from settings: AppSettings) {
        originID = settings.defaultOriginStationID
        destinationID = settings.defaultDestinationStationID
        budgetText = settings.defaultBudget == settings.defaultBudget.rounded()
            ? String(format: "%.0f", settings.defaultBudget)
            : String(format: "%.2f", settings.defaultBudget)
        minimumTransfer = min(90, max(10, ((settings.minimumTransferMinutes + 2) / 5) * 5))
        returnHour = min(23, max(0, settings.preferredReturnHour))
        returnMinute = min(55, max(0, (settings.preferredReturnMinute / 5) * 5))
    }

    private func save() {
        guard appState.station(id: originID) != nil, appState.station(id: destinationID) != nil else {
            setMessage("Выберите существующие станции отправления и назначения.", isError: true)
            return
        }
        guard originID != destinationID else {
            setMessage("Станции отправления и назначения должны различаться.", isError: true)
            return
        }
        guard let budget = AppNumberField.parse(budgetText), budget >= 0 else {
            setMessage("Введите бюджет числом не меньше нуля, например 300.", isError: true)
            return
        }
        appState.settings.defaultOriginStationID = originID
        appState.settings.defaultDestinationStationID = destinationID
        appState.settings.defaultBudget = budget
        appState.settings.minimumTransferMinutes = minimumTransfer
        appState.settings.preferredReturnHour = returnHour
        appState.settings.preferredReturnMinute = returnMinute
        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
        setMessage("Параметры по умолчанию сохранены. Они будут применяться к новым поездкам.", isError: false)
    }

    private func applyBudgetToActiveTrip() {
        guard let trip = appState.activeTrip else {
            setMessage("Нет активной поездки: сначала создайте или выберите поездку.", isError: true)
            return
        }
        guard let budget = AppNumberField.parse(budgetText), budget >= 0 else {
            setMessage("Введите бюджет числом не меньше нуля, например 300.", isError: true)
            return
        }
        appState.settings.defaultBudget = budget
        if appState.updateTripBudget(tripID: trip.id, budget: budget) {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
            setMessage("Бюджет активной поездки «\(trip.title)» обновлён: \(Money.format(budget)). Бюджет по умолчанию тоже сохранён.", isError: false)
        } else {
            setMessage("Не удалось обновить бюджет активной поездки.", isError: true)
        }
    }

    private func setMessage(_ text: String, isError: Bool) {
        message = text
        messageIsError = isError
        if isError {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
        }
    }
}

// MARK: - Battery

/// Глобальный режим экономии заряда: влияет на GPS, фоновые задачи,
/// обновление Live Activity, автообновление расписания и частоту таймеров.
struct BatterySettingsSection: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Энергосбережение",
                    subtitle: "Меньше расход заряда в поездке и в фоне",
                    icon: "battery.75percent"
                )

                ToggleRow(
                    title: "Экономить заряд",
                    subtitle: "Реже обновлять GPS, проверять сигнал и пересчитывать интерфейс, приостановить фоновое отслеживание, реже обновлять Live Activity и расписание.",
                    icon: "battery.50percent",
                    isOn: settingsBinding(\.batterySaverEnabled, in: appState)
                )
                .accessibilityIdentifier("settings.batterySaver")

                if appState.settings.batterySaverEnabled {
                    VStack(spacing: 8) {
                        DetailRow(
                            title: "Обновление GPS",
                            value: "фильтр \(Int(appState.settings.effectiveDistanceFilter)) м",
                            icon: "location.fill"
                        )
                        DetailRow(
                            title: "Проверка этапа",
                            value: "каждые \(Int(appState.settings.effectivePhaseWatcherInterval)) с",
                            icon: "clock.fill"
                        )
                        DetailRow(
                            title: "Пересчёт Live Activity",
                            value: "каждые \(Int(appState.settings.effectiveLiveActivityResyncInterval / 60)) мин",
                            icon: "rectangle.topthird.inset.filled"
                        )
                        DetailRow(
                            title: "Автообновление расписания",
                            value: "каждые \(appState.settings.effectiveRefreshIntervalMinutes) мин",
                            icon: "arrow.clockwise"
                        )
                    }
                    NoticeBanner(
                        text: "Фоновое отслеживание приостановлено. Напоминания и Live Activity продолжают работать; источник данных показывается честно, а при отсутствии свежих обновлений — «устарело».",
                        icon: "info.circle.fill",
                        tint: Theme.textSecondary
                    )
                }

                Text("Режим экономии не отключает напоминания и Live Activity и не подменяет данные: он только снижает частоту обновлений и расход GPS. Локальный переключатель «Экономить заряд» в разделе геолокации продолжает действовать отдельно для GPS.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - GPS

struct GPSSettingsSection: View {
    @EnvironmentObject private var appState: AppState

    private var authorizationStatus: CLAuthorizationStatus {
        appState.gpsState.authorizationStatus
    }

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Геолокация",
                    subtitle: "Позиция для сопровождения поездки, карты и расстояния до вокзала",
                    icon: "location.fill"
                )

                VStack(spacing: 8) {
                    DetailRow(title: "Разрешение", value: appState.gpsState.authorizationTitle, icon: "checkmark.shield.fill")
                    DetailRow(title: "Состояние GPS", value: appState.gpsSummaryText, icon: "antenna.radiowaves.left.and.right")
                    if let accuracy = appState.gpsState.accuracyText {
                        DetailRow(title: "Точность", value: accuracy, icon: "scope")
                    }
                    if let lastUpdate = appState.gpsState.lastUpdate {
                        DetailRow(title: "Последнее обновление", value: DateFormatters.history.string(from: lastUpdate), icon: "clock.fill")
                    }
                }

                if let error = appState.gpsState.errorMessage {
                    NoticeBanner(text: error, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                }

                HStack(spacing: 10) {
                    if authorizationStatus == .notDetermined || authorizationStatus == .authorizedWhenInUse {
                        Button {
                            Haptics.impact(enabled: appState.settings.hapticsEnabled, style: .light)
                            appState.requestLocationPermission()
                        } label: {
                            Label(
                                authorizationStatus == .authorizedWhenInUse && appState.settings.backgroundTrackingEnabled
                                    ? "Разрешить доступ всегда"
                                    : "Запросить доступ",
                                systemImage: "location.circle.fill"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .secondaryAction()
                        .accessibilityIdentifier("settings.requestLocation")
                    }
                    if authorizationStatus == .denied || authorizationStatus == .restricted {
                        Button {
                            appState.openSystemSettings()
                        } label: {
                            Label("Системные настройки", systemImage: "gearshape.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .secondaryAction()
                        .accessibilityIdentifier("settings.openSystemSettings")
                    }
                }

                if authorizationStatus == .authorizedWhenInUse,
                   appState.settings.backgroundTrackingEnabled,
                   !appState.settings.batterySaverEnabled {
                    Button {
                        appState.requestBackgroundLocationPermission()
                    } label: {
                        Label("Запросить фоновый доступ «Всегда»", systemImage: "location.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("settings.requestBackgroundLocation")
                }

                if authorizationStatus == .authorizedAlways {
                    NoticeBanner(
                        text: "Доступ к геолокации разрешён всегда. Фоновое отслеживание всё равно работает только при включённом переключателе и во время сопровождения поездки.",
                        icon: "checkmark.circle.fill",
                        tint: Theme.positive
                    )
                }

                HairlineDivider()

                ToggleRow(
                    title: "Использовать геолокацию",
                    subtitle: "Отслеживание хода поездки, прогресс, расстояние и время до вокзала. Координаты не отправляются в сеть.",
                    icon: "location.fill",
                    isOn: settingsBinding(\.gpsEnabled, in: appState)
                )
                .accessibilityIdentifier("settings.gpsEnabled")

                ToggleRow(
                    title: "Фоновое отслеживание",
                    subtitle: appState.settings.batterySaverEnabled
                        ? "Приостановлено глобальным режимом экономии заряда."
                        : "Обновлять позицию при свёрнутом приложении. Требует разрешения «Всегда»; iOS может ограничивать фоновые обновления.",
                    icon: "moon.fill",
                    isOn: settingsBinding(\.backgroundTrackingEnabled, in: appState)
                )
                .disabled(!appState.settings.gpsEnabled || appState.settings.batterySaverEnabled)
                .accessibilityIdentifier("settings.backgroundTracking")

                ToggleRow(
                    title: "Экономить заряд (GPS)",
                    subtitle: "Локально для геолокации: реже запросы и больше фильтр расстояния. Глобальный режим экономии усиливает ограничения для всего приложения.",
                    icon: "battery.50percent",
                    isOn: settingsBinding(\.lowPowerGPS, in: appState)
                )
                .disabled(!appState.settings.gpsEnabled)
                .accessibilityIdentifier("settings.lowPowerGPS")

                pickerRow(title: "Частота обновлений", icon: "timer") {
                    Picker("Частота обновлений", selection: settingsBinding(\.gpsUpdateFrequency, in: appState)) {
                        ForEach(GPSUpdateFrequency.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .labelsHidden()
                    .tint(Theme.accent)
                    .accessibilityIdentifier("settings.gpsFrequency")
                }

                pickerRow(title: "Точность", icon: "scope") {
                    Picker("Точность", selection: settingsBinding(\.gpsAccuracy, in: appState)) {
                        ForEach(GPSAccuracyMode.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .labelsHidden()
                    .tint(Theme.accent)
                    .accessibilityIdentifier("settings.gpsAccuracy")
                }

                Text("GPS включается только во время сопровождения поездки после подтверждения билетов, если геолокация разрешена. При потере сигнала или отсутствии разрешения приложение честно показывает это и не подставляет координаты. Глобальный режим экономии заряда дополнительно ограничивает точность до ±10 м, увеличивает фильтр расстояния и отключает фоновые обновления.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func pickerRow<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 8)
            content()
        }
    }
}

// MARK: - Live Activity

struct LiveActivitySettingsSection: View {
    @EnvironmentObject private var appState: AppState

    @State private var isSyncing = false

    private var statusTint: Color {
        switch appState.liveActivityStatus {
        case .active: return Theme.positive
        case .error: return Theme.danger
        case .disabled, .unavailable: return Theme.warning
        case .inactive: return Theme.textSecondary
        }
    }

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Live Activity и экран блокировки",
                    subtitle: "Этап поездки, ближайшее событие и обратный отсчёт в Dynamic Island и на экране блокировки",
                    icon: "rectangle.topthird.inset.filled"
                )

                ToggleRow(
                    title: "Включить Live Activity",
                    subtitle: "Показывать сопровождение активной поездки на экране блокировки и в Dynamic Island, если устройство это поддерживает.",
                    icon: "sparkles",
                    isOn: settingsBinding(\.liveActivitiesEnabled, in: appState)
                )
                .accessibilityIdentifier("settings.liveActivities")

                ToggleRow(
                    title: "Запускать автоматически",
                    subtitle: "Начинать сопровождение при переходе поездки в этап «В пути» или «В городе».",
                    icon: "play.circle.fill",
                    isOn: settingsBinding(\.liveActivityAutoStart, in: appState)
                )
                .disabled(!appState.settings.liveActivitiesEnabled)
                .accessibilityIdentifier("settings.liveActivityAutoStart")

                HStack(spacing: 10) {
                    Label("После завершения поездки", systemImage: "flag.checkered")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    Picker("После завершения поездки", selection: settingsBinding(\.liveActivityEndBehavior, in: appState)) {
                        ForEach(LiveActivityEndBehavior.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .labelsHidden()
                    .tint(Theme.accent)
                    .accessibilityIdentifier("settings.liveActivityEndBehavior")
                }
                .disabled(!appState.settings.liveActivitiesEnabled)

                NoticeBanner(
                    text: appState.liveActivityStatus.title,
                    icon: appState.liveActivityStatus == .active ? "checkmark.circle.fill" : "info.circle.fill",
                    tint: statusTint
                )
                .accessibilityIdentifier("settings.liveActivityStatus")

                if let message = appState.liveActivityMessage, !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    isSyncing = true
                    Task {
                        await appState.syncLiveActivity()
                        isSyncing = false
                        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isSyncing {
                            ProgressView()
                                .tint(Theme.accent)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Text(isSyncing ? "Синхронизируем…" : "Синхронизировать Live Activity")
                    }
                    .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .disabled(isSyncing || !appState.settings.liveActivitiesEnabled)
                .accessibilityIdentifier("settings.syncLiveActivity")

                Text("Live Activity показывает только реальные данные: этап поездки, событие из расписания или ручных отметок и состояние GPS. Если расписание встроенное или из кэша, виджет прямо пишет «снимок или кэш» и не называет данные live. Доступность зависит от версии iOS и настроек экрана блокировки; на симуляторе виджет может не отображаться.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

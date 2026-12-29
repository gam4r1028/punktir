import Foundation
import Combine
import CoreLocation
import UserNotifications
import UIKit

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case route
    case journey
    case map
    case companion

    var id: String { rawValue }

    var title: String {
        switch self {
        case .route: return "Маршрут"
        case .journey: return "В пути"
        case .map: return "Карта"
        case .companion: return "Компаньон"
        }
    }

    var shortTitle: String {
        switch self {
        case .route: return "Маршрут"
        case .journey: return "В пути"
        case .map: return "Карта"
        case .companion: return "Компаньон"
        }
    }

    var icon: String {
        switch self {
        case .route: return "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .journey: return "tram.fill"
        case .map: return "map.fill"
        case .companion: return "backpack.fill"
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var icon: String = "checkmark.circle.fill"
    var showsExpenseUndo: Bool = false
}

struct GiftExpensePrompt: Identifiable, Equatable {
    var tripID: UUID
    var giftID: UUID
    var giftTitle: String
    var recipient: String
    var suggestedAmount: Double

    var id: String { "\(tripID.uuidString)-\(giftID.uuidString)" }
}

/// Единое состояние приложения для всех четырёх вкладок. Хранит поездки,
/// настройки, снимок расписания и историю обновлений; координирует GPS,
/// уведомления, Live Activity и фоновое обновление расписания.
@MainActor
final class AppState: ObservableObject {
    // MARK: - Persisted state

    @Published var trips: [Trip] = []
    @Published var activeTripID: UUID?
    @Published var settings: AppSettings = .default {
        didSet { settingsDidChange(from: oldValue) }
    }
    @Published var schedule: ScheduleSnapshot = ScheduleSnapshot()
    @Published var customStations: [Station] = []
    @Published var updateHistory: [ScheduleUpdateRecord] = []
    @Published var onboardingCompleted: Bool = false

    // MARK: - Transient UI / service state

    @Published var selectedTab: AppTab = .route
    @Published var isRefreshingSchedule: Bool = false
    @Published var refreshBanner: String?
    @Published var scheduleRefreshError: String?
    @Published var storageErrorMessage: String?
    @Published var toast: ToastMessage?
    @Published var giftExpensePrompt: GiftExpensePrompt?
    @Published var gpsState: GPSState = GPSState()
    @Published var notificationStatus: UNAuthorizationStatus = .notDetermined
    @Published var plannedNotificationsCount: Int = 0
    @Published var liveActivityStatus: LiveActivityStatus = .inactive
    @Published var liveActivityMessage: String?
    @Published var mapTargetStationID: String?
    @Published private(set) var lastDeletedExpense: Expense?

    // MARK: - Dependencies

    let persistence: PersistenceService
    let gps: GPSService
    let liveActivityService: LiveActivityService
    let notificationService: NotificationService
    private let belZhDService: BelZhDService
    private let bundledStations: [Station]
    private let emptySnapshot: ScheduleSnapshot

    private var cancellables = Set<AnyCancellable>()
    private var autoRefreshTask: Task<Void, Never>?
    private var phaseWatcherTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var lastDeletedExpenseTripID: UUID?
    private var lastLiveActivitySyncAt: Date?
    private var isRestoring = true

    // MARK: - Init

    init() {
        let persistence = PersistenceService()
        self.persistence = persistence
        self.gps = GPSService()
        self.liveActivityService = LiveActivityService()
        self.notificationService = NotificationService()
        self.belZhDService = BelZhDService()
        self.bundledStations = BundledResources.loadStations()
        self.emptySnapshot = ScheduleDataPolicy.empty

        var loaded = PersistedState()
        var loadError: String?
        do {
            loaded = try persistence.load()
        } catch {
            loadError = error.localizedDescription
        }

        self.trips = loaded.trips.map { trip in
            var copy = trip
            copy.selectedRoute = trip.selectedRoute.map(SelectedRouteReconciler.cached)
            if copy.selectedRoute != nil, loaded.schedule?.parserRevision != ScheduleDataPolicy.parserRevision {
                copy.scheduleWarning = "Маршрут сохранён старой версией. Загрузите расписание БЖД, чтобы проверить поезда."
            }
            return copy
        }
        self.activeTripID = loaded.activeTripID ?? loaded.trips.first?.id
        self.settings = loaded.settings
        self.customStations = loaded.customStations
        self.updateHistory = loaded.updateHistory
        self.onboardingCompleted = loaded.onboardingCompleted

        if let saved = Self.normalizePersistedSchedule(loaded.schedule), !saved.segments.isEmpty {
            self.schedule = saved
        } else {
            self.schedule = emptySnapshot
        }

        let isUITesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")
        if isUITesting {
            self.onboardingCompleted = true
        }
        if self.onboardingCompleted, self.trips.isEmpty {
            let trip = DefaultTripFactory.suggested(settings: loaded.settings)
            self.trips = [trip]
            self.activeTripID = trip.id
        }
        if let active = self.activeTripID, !self.trips.contains(where: { $0.id == active }) {
            self.activeTripID = self.trips.first?.id
        }
        self.storageErrorMessage = loadError
        self.isRestoring = false

        notificationService.onOpenTrip = { [weak self] id in
            guard let url = URL(string: "punktir://trip/\(id.uuidString)") else { return }
            self?.handleIncomingURL(url)
        }

        gps.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                self.gpsState = state
                self.handleGPSStateChange()
            }
            .store(in: &cancellables)

        configureGPS()
        restartAutoRefreshTimer()
        startPhaseWatcher()
        reconcilePhases()
        Task { await self.bootstrapAsyncState() }
    }

    private static func normalizePersistedSchedule(_ snapshot: ScheduleSnapshot?) -> ScheduleSnapshot? {
        ScheduleDataPolicy.restore(snapshot)
    }

    private func bootstrapAsyncState() async {
        await refreshNotificationStatus()
        await scheduleNotifications(requestPermission: false)
        await syncLiveActivity()
    }

    // MARK: - Derived state

    var allStations: [Station] {
        bundledStations + customStations
    }

    var activeTripIndex: Int? {
        guard let activeTripID else { return nil }
        return trips.firstIndex(where: { $0.id == activeTripID })
    }

    var activeTrip: Trip? {
        guard let index = activeTripIndex else { return nil }
        return trips[index]
    }

    var sortedTrips: [Trip] {
        trips.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted { return !lhs.isCompleted }
            return lhs.outboundDate < rhs.outboundDate
        }
    }

    var completedTrips: [Trip] {
        trips.filter(\.isCompleted)
    }

    func station(id: String) -> Station? {
        allStations.first(where: { $0.id == id })
    }

    func stationName(id: String) -> String {
        station(id: id)?.shortName ?? id
    }

    func trip(id: UUID) -> Trip? {
        trips.first(where: { $0.id == id })
    }

    func hubStations() -> [Station] {
        if let id = activeTrip?.transferStationID, let selected = station(id: id) { return [selected] }
        // Для других направлений не навязываем Жлобин и Калинковичи.
        if let trip = activeTrip,
           Set([trip.originStationID, trip.destinationStationID]) != Set(["svetlogorsk", "gomel"]) { return [] }
        return RouteSearchService.hubStationIDs.compactMap { station(id: $0) }
    }

    var canUndoExpenseDelete: Bool { lastDeletedExpense != nil }

    // MARK: - Persistence

    private func makePersistedState() -> PersistedState {
        var state = PersistedState()
        state.trips = trips
        state.activeTripID = activeTripID
        state.settings = settings
        state.schedule = schedule
        state.customStations = customStations
        state.updateHistory = updateHistory
        state.onboardingCompleted = onboardingCompleted
        return state
    }

    func persist() {
        guard !isRestoring else { return }
        do {
            try persistence.save(makePersistedState())
            if storageErrorMessage != nil { storageErrorMessage = nil }
        } catch {
            storageErrorMessage = "Не удалось сохранить данные: \(error.localizedDescription)"
        }
    }

    // MARK: - Settings side effects

    private func settingsDidChange(from oldValue: AppSettings) {
        guard !isRestoring else { return }
        persist()

        let batteryChanged = oldValue.batterySaverEnabled != settings.batterySaverEnabled
        let gpsChanged = oldValue.gpsEnabled != settings.gpsEnabled
            || oldValue.backgroundTrackingEnabled != settings.backgroundTrackingEnabled
            || oldValue.lowPowerGPS != settings.lowPowerGPS
            || oldValue.gpsUpdateFrequency != settings.gpsUpdateFrequency
            || oldValue.gpsAccuracy != settings.gpsAccuracy
            || batteryChanged
        if oldValue.backgroundTrackingEnabled != settings.backgroundTrackingEnabled,
           settings.backgroundTrackingEnabled,
           !settings.batterySaverEnabled {
            gps.requestAlwaysAuthorization()
        }
        if gpsChanged { configureGPS() }

        if oldValue.notificationsEnabled != settings.notificationsEnabled || oldValue.notifications != settings.notifications {
            let turningOn = !oldValue.notificationsEnabled && settings.notificationsEnabled
            Task { await scheduleNotifications(requestPermission: turningOn) }
        }

        if oldValue.liveActivitiesEnabled != settings.liveActivitiesEnabled
            || oldValue.liveActivityAutoStart != settings.liveActivityAutoStart
            || oldValue.liveActivityEndBehavior != settings.liveActivityEndBehavior {
            Task { await syncLiveActivity() }
        }

        if oldValue.onlineRefreshEnabled != settings.onlineRefreshEnabled
            || oldValue.cacheOnly != settings.cacheOnly
            || oldValue.refreshIntervalMinutes != settings.refreshIntervalMinutes
            || batteryChanged {
            restartAutoRefreshTimer()
        }
        if batteryChanged {
            startPhaseWatcher()
        }
    }

    // MARK: - GPS

    func configureGPS() {
        var shouldTrack = false
        if let trip = activeTrip {
            shouldTrack = settings.gpsEnabled && trip.ticketPurchased && trip.phase.isAccompanied
        }
        gps.configure(settings: settings, shouldTrack: shouldTrack)
    }

    func requestLocationPermission() {
        switch gpsState.authorizationStatus {
        case .notDetermined:
            gps.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            if settings.backgroundTrackingEnabled, !settings.batterySaverEnabled {
                gps.requestAlwaysAuthorization()
            }
        default:
            break
        }
    }

    func requestBackgroundLocationPermission() {
        gps.requestAlwaysAuthorization()
    }

    func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func handleGPSStateChange() {
        guard !isRestoring else { return }
        if let trip = activeTrip, trip.ticketPurchased, trip.phase.isAccompanied, gpsState.isTracking {
            let before = trip.phase
            reconcilePhases()
            if let updated = activeTrip, updated.phase != before {
                Task { await syncLiveActivity() }
            }
        }
    }

    var gpsSummaryText: String {
        guard settings.gpsEnabled else { return "GPS выключен" }
        switch gpsState.authorizationStatus {
        case .notDetermined: return "GPS: разрешение не запрошено"
        case .denied, .restricted: return "GPS: нет доступа"
        case .authorizedAlways, .authorizedWhenInUse:
            if gpsState.signalLost { return "GPS: сигнал потерян" }
            if let accuracy = gpsState.accuracyText { return "GPS: \(accuracy)" }
            return "GPS: ожидание сигнала"
        @unknown default: return "GPS: неизвестно"
        }
    }

    // MARK: - Toasts

    func showToast(_ text: String, icon: String = "checkmark.circle.fill", undo: Bool = false) {
        let message = ToastMessage(text: text, icon: icon, showsExpenseUndo: undo)
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_200_000_000)
            guard !Task.isCancelled else { return }
            if self?.toast?.id == message.id {
                self?.toast = nil
            }
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }

    // MARK: - Onboarding & trip CRUD

    func completeOnboarding(
        originID: String,
        destinationID: String,
        outboundDate: Date,
        returnDate: Date,
        budget: Double,
        gpsEnabled: Bool,
        notificationsEnabled: Bool
    ) {
        isRestoring = true
        settings.defaultOriginStationID = originID
        settings.defaultDestinationStationID = destinationID
        settings.defaultBudget = max(0, budget)
        settings.gpsEnabled = gpsEnabled
        settings.notificationsEnabled = notificationsEnabled
        isRestoring = false

        if trips.isEmpty {
            let trip = Trip(
                title: "\(stationName(id: originID)) — \(stationName(id: destinationID))",
                originStationID: originID,
                destinationStationID: destinationID,
                outboundDate: outboundDate,
                returnDate: returnDate,
                budgetTotal: max(0, budget),
                minimumTransferMinutes: settings.minimumTransferMinutes,
                preferredReturnHour: settings.preferredReturnHour,
                preferredReturnMinute: settings.preferredReturnMinute
            )
            trips = [trip]
            activeTripID = trip.id
        }
        onboardingCompleted = true
        selectedTab = .route
        persist()
        configureGPS()
        restartAutoRefreshTimer()
        Task {
            // Системный запрос появится при подтверждении билетов, когда есть
            // конкретные события поездки, а не на приветственном экране.
            await scheduleNotifications(requestPermission: false)
            await syncLiveActivity()
        }
    }

    @discardableResult
    func createTrip(
        title: String,
        originID: String,
        destinationID: String,
        outboundDate: Date,
        returnDate: Date,
        budget: Double,
        minimumTransferMinutes: Int,
        preferredReturnHour: Int,
        preferredReturnMinute: Int,
        transferStationID: String? = nil
    ) -> UUID {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackTitle = "\(stationName(id: originID)) — \(stationName(id: destinationID))"
        var trip = Trip(
            title: trimmed.isEmpty ? fallbackTitle : trimmed,
            originStationID: originID,
            destinationStationID: destinationID,
            outboundDate: outboundDate,
            returnDate: returnDate,
            budgetTotal: max(0, budget),
            minimumTransferMinutes: max(5, minimumTransferMinutes),
            preferredReturnHour: preferredReturnHour,
            preferredReturnMinute: preferredReturnMinute
        )
        trip.transferStationID = transferStationID
        trips.append(trip)
        activeTripID = trip.id
        selectedTab = .route
        persist()
        activateCurrentTripSideEffects(endingExistingActivities: true)
        showToast("Поездка создана", icon: "plus.circle.fill")
        return trip.id
    }

    /// Редактирование доступно только до подтверждения билетов. Изменение
    /// параметров сбрасывает выбранный маршрут, чтобы не подтвердить билеты на
    /// несуществующую комбинацию.
    @discardableResult
    func updateTripPlanning(
        tripID: UUID,
        title: String,
        originID: String,
        destinationID: String,
        outboundDate: Date,
        returnDate: Date,
        budget: Double,
        minimumTransferMinutes: Int,
        preferredReturnHour: Int,
        preferredReturnMinute: Int,
        transferStationID: String? = nil
    ) -> Bool {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        var trip = trips[index]
        guard trip.isEditablePlanning else {
            showToast("Параметры нельзя менять после подтверждения билетов", icon: "lock.fill")
            return false
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        trip.title = trimmed.isEmpty ? "\(stationName(id: originID)) — \(stationName(id: destinationID))" : trimmed
        trip.originStationID = originID
        trip.destinationStationID = destinationID
        trip.transferStationID = transferStationID
        trip.outboundDate = BelarusTime.startOfDay(outboundDate)
        trip.returnDate = max(trip.outboundDate, BelarusTime.startOfDay(returnDate))
        trip.budgetTotal = max(0, budget)
        trip.minimumTransferMinutes = max(5, minimumTransferMinutes)
        trip.preferredReturnHour = preferredReturnHour
        trip.preferredReturnMinute = preferredReturnMinute
        if trip.selectedRoute != nil {
            trip.selectedRoute = nil
            trip.phase = .planning
            trip.phaseChangedAt = Date()
        }
        trip.updatedAt = Date()
        trips[index] = trip
        persist()
        showToast("Параметры поездки обновлены. Выберите маршрут заново.", icon: "arrow.triangle.2.circlepath")
        return true
    }

    /// Изменение общего бюджета доступно на любом этапе поездки: это не меняет
    /// выбранный маршрут, расходы и напоминания, а только пересчитывает остаток.
    @discardableResult
    func updateTripBudget(tripID: UUID, budget: Double) -> Bool {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        let value = max(0, budget)
        trips[index].budgetTotal = value
        trips[index].updatedAt = Date()
        persist()
        showToast("Бюджет поездки обновлён: \(Money.format(value))", icon: "banknote.fill")
        return true
    }

    func switchTrip(to id: UUID) {
        guard trips.contains(where: { $0.id == id }) else { return }
        activeTripID = id
        selectedTab = .route
        persist()
        activateCurrentTripSideEffects(endingExistingActivities: true)
    }

    func deleteTrip(_ id: UUID) {
        guard let index = trips.firstIndex(where: { $0.id == id }) else { return }
        let removed = trips[index]
        for entry in removed.diary {
            persistence.deletePhotos(named: entry.photoFileNames)
        }
        let wasActive = activeTripID == id
        trips.remove(at: index)
        if wasActive {
            activeTripID = trips.first?.id
        }
        persist()
        if wasActive {
            activateCurrentTripSideEffects(endingExistingActivities: true)
        }
        showToast("Поездка удалена", icon: "trash.fill")
    }

    private func activateCurrentTripSideEffects(endingExistingActivities: Bool) {
        reconcilePhases()
        configureGPS()
        restartAutoRefreshTimer()
        Task {
            if endingExistingActivities {
                await liveActivityService.endAll(immediately: true)
            }
            await syncLiveActivity()
            await scheduleNotifications(requestPermission: false)
        }
    }

    // MARK: - Route selection & tickets

    @discardableResult
    func selectRoute(tripID: UUID, option: RouteOption, now: Date = Date()) -> Bool {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        var trip = trips[index]
        guard trip.isEditablePlanning else {
            showToast("Маршрут уже закреплён. Используйте замену маршрута до отправления.", icon: "lock.fill")
            return false
        }
        trip.selectedRoute = option
        trip.phase = .routeSelected
        trip.phaseChangedAt = now
        trip.manual = ManualTripProgress()
        trip.updatedAt = now
        trips[index] = trip
        persist()
        showToast("Маршрут выбран. Теперь подтвердите покупку билетов.", icon: "checkmark.circle.fill")
        return true
    }

    func canConfirmTickets(_ trip: Trip) -> Bool {
        trip.selectedRoute != nil && !trip.ticketPurchased && trip.isEditablePlanning
    }

    /// Подтверждение покупки билетов. Приложение не покупает билеты: оно
    /// фиксирует факт покупки, цену, расход в бюджете, напоминания и Live Activity.
    @discardableResult
    func confirmTickets(tripID: UUID, priceOverride: Double? = nil, now: Date = Date()) -> Bool {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        var trip = trips[index]
        guard let route = trip.selectedRoute, !trip.ticketPurchased, trip.isEditablePlanning else { return false }
        let resolvedAmount: Double?
        if let priceOverride {
            resolvedAmount = priceOverride
        } else {
            resolvedAmount = route.pricedTotal
        }
        guard let amount = resolvedAmount, amount >= 0 else {
            showToast("Не удалось определить стоимость билетов. Укажите цену вручную.", icon: "exclamationmark.triangle.fill")
            return false
        }

        trip.ticketPurchased = true
        trip.ticketsPurchasedAt = now
        trip.ticketPriceOverride = priceOverride
        trip.phase = .preparation
        trip.phaseChangedAt = now
        trip.manual = ManualTripProgress()
        trip.completedAt = nil
        trip.expenses.removeAll { $0.source == .ticket }
        let expense = Expense(
            title: ticketExpenseTitle(for: trip),
            amount: amount,
            category: .tickets,
            date: now,
            note: "Покупка подтверждена вручную. Приложение не оформляет билеты на pass.rw.by.",
            source: .ticket,
            createdAt: now
        )
        trip.expenses.append(expense)
        trip.updatedAt = now
        trips[index] = trip
        persist()
        configureGPS()
        Task {
            await scheduleNotifications(requestPermission: true)
            await syncLiveActivity()
        }
        showToast("Билеты подтверждены. В бюджет добавлено \(Money.format(amount)).", icon: "ticket.fill")
        return true
    }

    private func ticketExpenseTitle(for trip: Trip) -> String {
        "Билеты: \(stationName(id: trip.originStationID)) — \(stationName(id: trip.destinationStationID))"
    }

    /// Отмена подтверждения билетов доступна до отправления. Удаляет связанный
    /// расход, напоминания и Live Activity.
    @discardableResult
    func revertTicketPurchase(tripID: UUID, now: Date = Date()) -> Bool {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        var trip = trips[index]
        guard trip.ticketPurchased, let route = trip.selectedRoute else { return false }
        guard trip.phase == .preparation, now < route.outboundDeparture else {
            showToast("Покупку билетов можно отменить только до отправления.", icon: "exclamationmark.triangle.fill")
            return false
        }
        trip.ticketPurchased = false
        trip.ticketsPurchasedAt = nil
        trip.ticketPriceOverride = nil
        trip.expenses.removeAll { $0.source == .ticket }
        trip.phase = .routeSelected
        trip.phaseChangedAt = now
        trip.manual = ManualTripProgress()
        trip.updatedAt = now
        trips[index] = trip
        persist()
        configureGPS()
        Task {
            await scheduleNotifications(requestPermission: false)
            await syncLiveActivity()
        }
        showToast("Покупка билетов отменена, расход удалён из бюджета", icon: "arrow.uturn.backward.circle.fill")
        return true
    }

    /// Полная отмена выбранного маршрута. Если билеты уже подтверждены до
    /// отправления, вместе с маршрутом безопасно отменяется и подтверждение:
    /// расход на билеты удаляется, напоминания и Live Activity отключаются.
    @discardableResult
    func cancelSelectedRoute(tripID: UUID, now: Date = Date()) -> Bool {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        var trip = trips[index]
        guard let route = trip.selectedRoute else { return false }
        guard !trip.isCompleted else {
            showToast("Завершённую поездку нельзя изменить.", icon: "lock.fill")
            return false
        }
        let hadTickets = trip.ticketPurchased
        if hadTickets {
            guard trip.phase == .preparation, now < route.outboundDeparture else {
                showToast("Маршрут нельзя отменить после отправления.", icon: "exclamationmark.triangle.fill")
                return false
            }
            trip.ticketPurchased = false
            trip.ticketsPurchasedAt = nil
            trip.ticketPriceOverride = nil
            trip.expenses.removeAll { $0.source == .ticket }
        } else {
            guard trip.isEditablePlanning else {
                showToast("Маршрут нельзя отменить после отправления.", icon: "exclamationmark.triangle.fill")
                return false
            }
        }
        trip.selectedRoute = nil
        trip.phase = .planning
        trip.phaseChangedAt = now
        trip.manual = ManualTripProgress()
        trip.updatedAt = now
        trips[index] = trip
        persist()
        configureGPS()
        Task {
            await scheduleNotifications(requestPermission: false)
            await syncLiveActivity()
        }
        showToast(
            hadTickets ? "Маршрут и покупка билетов отменены" : "Маршрут отменён. Можно выбрать другой.",
            icon: "xmark.circle.fill"
        )
        return true
    }

    func canChangeRoute(_ trip: Trip, now: Date = Date()) -> Bool {
        guard trip.ticketPurchased, trip.phase == .preparation, let route = trip.selectedRoute else { return false }
        return now < route.outboundDeparture
    }

    /// Замена маршрута до отправления. Возвращает изменение стоимости билетов
    /// (новая минус старая) либо nil, если замена недоступна.
    @discardableResult
    func changeRoute(tripID: UUID, option: RouteOption, now: Date = Date()) -> Double? {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return nil }
        var trip = trips[index]
        guard canChangeRoute(trip, now: now), let newTotal = option.pricedTotal else { return nil }
        let oldAmount = trip.ticketAmount
        trip.selectedRoute = option
        trip.routeChangesCount += 1
        trip.ticketPriceOverride = nil
        trip.manual = ManualTripProgress()
        if let expenseIndex = trip.expenses.firstIndex(where: { $0.source == .ticket }) {
            trip.expenses[expenseIndex].amount = newTotal
            trip.expenses[expenseIndex].title = ticketExpenseTitle(for: trip)
            trip.expenses[expenseIndex].date = now
        } else {
            trip.expenses.append(Expense(
                title: ticketExpenseTitle(for: trip),
                amount: newTotal,
                category: .tickets,
                date: now,
                note: "Покупка подтверждена вручную. Маршрут заменён в приложении.",
                source: .ticket,
                createdAt: now
            ))
        }
        trip.phase = .preparation
        trip.updatedAt = now
        trips[index] = trip
        persist()
        configureGPS()
        Task {
            await scheduleNotifications(requestPermission: false)
            await syncLiveActivity()
        }
        let delta = newTotal - oldAmount
        let deltaText: String
        if abs(delta) < 0.005 {
            deltaText = "стоимость не изменилась"
        } else {
            deltaText = "изменение бюджета: \(Money.signed(delta))"
        }
        showToast("Маршрут заменён, \(deltaText)", icon: "arrow.triangle.swap")
        return delta
    }

    // MARK: - Journey phases

    func reconcilePhases(now: Date = Date()) {
        guard !isRestoring else { return }
        var changed = false
        var activeChanged = false
        var activeCompleted = false
        for index in trips.indices {
            let trip = trips[index]
            guard trip.ticketPurchased, trip.selectedRoute != nil else { continue }
            let derived = JourneyEngine.phase(for: trip, now: now)
            if derived != trip.phase {
                trips[index].phase = derived
                trips[index].phaseChangedAt = now
                trips[index].updatedAt = now
                if derived == .completed {
                    trips[index].completedAt = trips[index].completedAt ?? now
                    if trips[index].manual.returnedHomeAt == nil {
                        trips[index].manual.returnedHomeAt = now
                    }
                    if trip.id == activeTripID { activeCompleted = true }
                }
                changed = true
                if trip.id == activeTripID { activeChanged = true }
            }
        }
        guard changed else { return }
        persist()
        if activeChanged {
            configureGPS()
            Task { await syncLiveActivity() }
            if activeCompleted {
                Task { await scheduleNotifications(requestPermission: false) }
            }
        }
    }

    func applyJourneyAction(_ action: JourneyAction, now: Date = Date()) {
        guard let index = activeTripIndex else { return }
        var trip = trips[index]
        guard trip.ticketPurchased, trip.selectedRoute != nil else { return }
        let before = trip.phase
        let phase = JourneyEngine.apply(action, to: &trip, now: now)
        trip.updatedAt = now
        trips[index] = trip
        persist()
        configureGPS()
        Task {
            await syncLiveActivity()
            if phase == .completed || before != phase {
                await scheduleNotifications(requestPermission: false)
            }
        }
        showToast("Этап: \(phase.title)", icon: phase.icon)
    }

    func completeTripManually(tripID: UUID, now: Date = Date()) {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return }
        var trip = trips[index]
        guard trip.ticketPurchased else { return }
        trip.phase = .completed
        trip.phaseChangedAt = now
        trip.completedAt = trip.completedAt ?? now
        trip.manual.returnedHomeAt = trip.manual.returnedHomeAt ?? now
        trip.updatedAt = now
        trips[index] = trip
        persist()
        configureGPS()
        Task {
            await syncLiveActivity()
            await scheduleNotifications(requestPermission: false)
        }
        showToast("Поездка завершена и добавлена в архив", icon: "flag.checkered")
    }

    private func startPhaseWatcher() {
        phaseWatcherTask?.cancel()
        phaseWatcherTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval = self?.settings.effectivePhaseWatcherInterval ?? 15
                let nanos = UInt64(max(1, interval) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled, let self else { break }
                self.reconcilePhases()
                if let last = self.lastLiveActivitySyncAt,
                   Date().timeIntervalSince(last) > self.settings.effectiveLiveActivityResyncInterval,
                   self.liveActivityStatus == .active {
                    await self.syncLiveActivity()
                }
            }
        }
    }

    // MARK: - Notifications

    func refreshNotificationStatus() async {
        notificationStatus = await notificationService.authorizationStatus()
    }

    func requestNotificationPermission() async {
        await scheduleNotifications(requestPermission: true)
    }

    func scheduleNotifications(requestPermission: Bool) async {
        guard let trip = activeTrip, trip.selectedRoute != nil, trip.ticketPurchased else {
            let status = await notificationService.reschedule(planned: [], enabled: false, requestPermission: false)
            notificationStatus = status
            plannedNotificationsCount = 0
            return
        }
        let planned = NotificationPlanner.plan(trip: trip, stations: allStations, preferences: settings.notifications)
        let status = await notificationService.reschedule(
            planned: planned,
            enabled: settings.notificationsEnabled,
            requestPermission: requestPermission
        )
        notificationStatus = status
        let allowed = status == .authorized || status == .provisional || status == .ephemeral
        plannedNotificationsCount = (settings.notificationsEnabled && allowed) ? notificationService.scheduledCount : 0
        if requestPermission, let error = notificationService.schedulingError {
            showToast(error, icon: "bell.slash")
        }
    }

    func plannedNotificationPreview() -> [PlannedNotification] {
        guard let trip = activeTrip else { return [] }
        return NotificationPlanner.plan(trip: trip, stations: allStations, preferences: settings.notifications)
    }

    // MARK: - Live Activity

    func syncLiveActivity(now: Date = Date()) async {
        guard let trip = activeTrip else {
            await liveActivityService.endAll(immediately: true)
            liveActivityStatus = settings.liveActivitiesEnabled ? .inactive : .disabled
            liveActivityMessage = nil
            lastLiveActivitySyncAt = now
            return
        }
        let result = await liveActivityService.sync(
            trip: trip,
            stations: allStations,
            enabled: settings.liveActivitiesEnabled,
            autoStart: settings.liveActivityAutoStart,
            endBehavior: settings.liveActivityEndBehavior,
            gpsText: gpsSummaryText,
            now: now
        )
        liveActivityStatus = result.status
        liveActivityMessage = result.message
        lastLiveActivitySyncAt = now
    }

    // MARK: - Schedule refresh

    func refreshActiveSchedule(userInitiated: Bool = true) async {
        guard !isRefreshingSchedule else { return }
        guard settings.onlineRefreshEnabled else {
            if userInitiated { showToast("Онлайн-обновление выключено в настройках", icon: "wifi.slash") }
            return
        }
        guard !settings.cacheOnly else {
            if userInitiated { showToast("Включён режим «только кэш»", icon: "internaldrive") }
            return
        }
        let trip = activeTrip ?? DefaultTripFactory.suggested(settings: settings)
        guard let origin = station(id: trip.originStationID), let destination = station(id: trip.destinationStationID) else {
            scheduleRefreshError = "Не найдены выбранные станции."
            if userInitiated { showToast("Не найдены выбранные станции", icon: "exclamationmark.triangle.fill") }
            return
        }
        guard origin.hasScheduleCode, destination.hasScheduleCode, origin.id != destination.id else {
            scheduleRefreshError = "Для выбранных станций не заполнены экспресс-коды."
            if userInitiated { showToast("Заполните экспресс-коды станций в настройках", icon: "exclamationmark.triangle.fill") }
            return
        }

        isRefreshingSchedule = true
        scheduleRefreshError = nil
        refreshBanner = nil
        defer { isRefreshingSchedule = false }

        do {
            let result = try await belZhDService.fetchSchedule(
                origin: origin,
                destination: destination,
                outboundDate: trip.outboundDate,
                returnDate: trip.returnDate,
                hubs: hubStations(),
                fetchedAt: Date()
            )
            let outcome = ScheduleMerger.merge(previous: schedule, result: result)
            schedule = outcome.snapshot
            for index in trips.indices {
                guard let route = trips[index].selectedRoute else { continue }
                let keys = Set(route.allSegments.map {
                    SchedulePairKey(fromStationID: $0.fromStationID, toStationID: $0.toStationID, dayKey: $0.dayKey)
                })
                guard !keys.isDisjoint(with: result.attemptedPairKeys) else { continue }
                let revision = SelectedRouteReconciler.reconcile(route, with: result,
                    minimumTransferMinutes: trips[index].minimumTransferMinutes)
                trips[index].selectedRoute = revision.route
                if keys.isSubset(of: result.successfulPairKeys) {
                    trips[index].scheduleWarning = revision.warning
                } else {
                    trips[index].scheduleWarning = revision.warning ?? trips[index].scheduleWarning
                }
            }
            updateHistory.insert(outcome.record, at: 0)
            if updateHistory.count > 20 { updateHistory = Array(updateHistory.prefix(20)) }
            refreshBanner = outcome.bannerText
            persist()
            reconcilePhases()
            await scheduleNotifications(requestPermission: false)
            await syncLiveActivity()
            if userInitiated { showToast(outcome.bannerText, icon: "arrow.triangle.2.circlepath.circle.fill") }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            scheduleRefreshError = message
            if let index = activeTripIndex, let route = trips[index].selectedRoute {
                trips[index].selectedRoute = SelectedRouteReconciler.cached(route)
            }
            var previous = schedule
            if previous.status == .live {
                previous.status = .cached
                previous.note = "Последнее обновление не удалось: \(message)"
            } else {
                previous.note = "Последнее обновление не удалось: \(message)"
            }
            schedule = previous
            let record = ScheduleUpdateRecord(
                date: Date(),
                status: .error,
                method: .web,
                attemptedPairs: 0,
                succeededPairs: 0,
                failedPairs: 0,
                priceChanges: [],
                scheduleChangedSegments: 0,
                message: message
            )
            updateHistory.insert(record, at: 0)
            if updateHistory.count > 20 { updateHistory = Array(updateHistory.prefix(20)) }
            persist()
            if userInitiated { showToast("Не удалось обновить расписание", icon: "exclamationmark.triangle.fill") }
        }
    }

    private func restartAutoRefreshTimer() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
        guard settings.onlineRefreshEnabled, !settings.cacheOnly else { return }
        let minutes = settings.effectiveRefreshIntervalMinutes
        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
                guard !Task.isCancelled, let self else { break }
                if self.activeTrip != nil {
                    await self.refreshActiveSchedule(userInitiated: false)
                }
            }
        }
    }

    func clearScheduleCache() {
        isRestoring = true
        let hadHistory = !updateHistory.isEmpty
        _ = hadHistory
        schedule = emptySnapshot
        refreshBanner = nil
        scheduleRefreshError = nil
        isRestoring = false
        persist()
        Task { await belZhDService.clearWebsiteData() }
        showToast("Кэш очищен. Загрузите расписание с БЖД.", icon: "arrow.counterclockwise.circle.fill")
    }

    // MARK: - Expenses

    @discardableResult
    func addExpense(tripID: UUID, title: String, amount: Double, category: ExpenseCategory, date: Date, note: String) -> Bool {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, amount > 0 else {
            showToast("Укажите название и сумму больше нуля", icon: "exclamationmark.triangle.fill")
            return false
        }
        let expense = Expense(title: trimmedTitle, amount: amount, category: category, date: date, note: note.trimmingCharacters(in: .whitespacesAndNewlines), source: .manual)
        trips[index].expenses.append(expense)
        trips[index].updatedAt = Date()
        persist()
        showToast("Расход добавлен: \(Money.format(amount))", icon: "plus.circle.fill")
        return true
    }

    @discardableResult
    func updateExpense(tripID: UUID, expenseID: UUID, title: String, amount: Double, category: ExpenseCategory, date: Date, note: String) -> Bool {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let expenseIndex = trips[tripIndex].expenses.firstIndex(where: { $0.id == expenseID }) else { return false }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, amount > 0 else {
            showToast("Укажите название и сумму больше нуля", icon: "exclamationmark.triangle.fill")
            return false
        }
        var trip = trips[tripIndex]
        var expense = trip.expenses[expenseIndex]
        guard expense.source == .manual else {
            showToast("Связанные расходы меняются через билеты или подарки", icon: "lock.fill")
            return false
        }
        expense.title = trimmedTitle
        expense.amount = amount
        expense.category = category
        expense.date = date
        expense.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        trip.expenses[expenseIndex] = expense
        trip.updatedAt = Date()
        trips[tripIndex] = trip
        persist()
        showToast("Расход обновлён", icon: "pencil.circle.fill")
        return true
    }

    /// Удалять можно только ручные расходы. Расходы на билеты и подарки
    /// управляются соответствующими сущностями, чтобы бюджет не расходился.
    @discardableResult
    func deleteExpense(tripID: UUID, expenseID: UUID) -> Bool {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let expenseIndex = trips[tripIndex].expenses.firstIndex(where: { $0.id == expenseID }) else { return false }
        let expense = trips[tripIndex].expenses[expenseIndex]
        guard expense.source == .manual else {
            let hint = expense.source == .ticket
                ? "Расход на билеты отменяется вместе с покупкой билетов до отправления."
                : "Расход на подарок меняется через статус подарка."
            showToast(hint, icon: "lock.fill")
            return false
        }
        trips[tripIndex].expenses.remove(at: expenseIndex)
        trips[tripIndex].updatedAt = Date()
        lastDeletedExpense = expense
        lastDeletedExpenseTripID = tripID
        persist()
        showToast("Расход удалён", icon: "trash.fill", undo: true)
        return true
    }

    func undoDeleteExpense() {
        guard let expense = lastDeletedExpense, let tripID = lastDeletedExpenseTripID,
              let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return }
        trips[tripIndex].expenses.append(expense)
        trips[tripIndex].updatedAt = Date()
        lastDeletedExpense = nil
        lastDeletedExpenseTripID = nil
        persist()
        dismissToast()
        showToast("Расход восстановлен", icon: "arrow.uturn.backward.circle.fill")
    }

    // MARK: - Gifts

    @discardableResult
    func addGift(tripID: UUID, recipient: String, title: String, estimatedCost: Double, shop: String, note: String, status: GiftStatus) -> Bool {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        let trimmedRecipient = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRecipient.isEmpty, !trimmedTitle.isEmpty else {
            showToast("Укажите получателя и название подарка", icon: "exclamationmark.triangle.fill")
            return false
        }
        var gift = Gift(
            recipient: trimmedRecipient,
            title: trimmedTitle,
            estimatedCost: max(0, estimatedCost),
            shop: shop.trimmingCharacters(in: .whitespacesAndNewlines),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            status: status
        )
        if status == .bought { gift.purchasedAt = Date() }
        trips[index].gifts.append(gift)
        trips[index].updatedAt = Date()
        persist()
        if status == .bought {
            giftExpensePrompt = GiftExpensePrompt(tripID: tripID, giftID: gift.id, giftTitle: gift.title, recipient: gift.recipient, suggestedAmount: gift.estimatedCost)
        } else {
            showToast("Подарок добавлен", icon: "gift.fill")
        }
        return true
    }

    @discardableResult
    func updateGift(tripID: UUID, giftID: UUID, recipient: String, title: String, estimatedCost: Double, shop: String, note: String, status: GiftStatus) -> Bool {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let giftIndex = trips[tripIndex].gifts.firstIndex(where: { $0.id == giftID }) else { return false }
        let trimmedRecipient = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRecipient.isEmpty, !trimmedTitle.isEmpty else {
            showToast("Укажите получателя и название подарка", icon: "exclamationmark.triangle.fill")
            return false
        }
        var trip = trips[tripIndex]
        var gift = trip.gifts[giftIndex]
        let oldStatus = gift.status
        gift.recipient = trimmedRecipient
        gift.title = trimmedTitle
        gift.estimatedCost = max(0, estimatedCost)
        gift.shop = shop.trimmingCharacters(in: .whitespacesAndNewlines)
        gift.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        gift.status = status
        if status == .bought, oldStatus != .bought {
            gift.purchasedAt = Date()
        } else if status != .bought {
            gift.purchasedAt = nil
            if let linked = gift.linkedExpenseID {
                trip.expenses.removeAll { $0.id == linked }
                gift.linkedExpenseID = nil
            }
        }
        trip.gifts[giftIndex] = gift
        trip.updatedAt = Date()
        trips[tripIndex] = trip
        persist()
        if status == .bought, oldStatus != .bought, gift.linkedExpenseID == nil {
            giftExpensePrompt = GiftExpensePrompt(tripID: tripID, giftID: gift.id, giftTitle: gift.title, recipient: gift.recipient, suggestedAmount: gift.estimatedCost)
        } else {
            showToast("Подарок обновлён", icon: "gift.fill")
        }
        return true
    }

    func setGiftStatus(tripID: UUID, giftID: UUID, status: GiftStatus) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let giftIndex = trips[tripIndex].gifts.firstIndex(where: { $0.id == giftID }) else { return }
        var trip = trips[tripIndex]
        var gift = trip.gifts[giftIndex]
        guard gift.status != status else { return }
        if status == .bought {
            gift.status = .bought
            gift.purchasedAt = Date()
            trip.gifts[giftIndex] = gift
            trip.updatedAt = Date()
            trips[tripIndex] = trip
            persist()
            if gift.linkedExpenseID == nil {
                giftExpensePrompt = GiftExpensePrompt(tripID: tripID, giftID: gift.id, giftTitle: gift.title, recipient: gift.recipient, suggestedAmount: gift.estimatedCost)
            }
        } else {
            let hadLinkedExpense = gift.linkedExpenseID != nil
            gift.status = status
            gift.purchasedAt = nil
            if let linked = gift.linkedExpenseID {
                trip.expenses.removeAll { $0.id == linked }
                gift.linkedExpenseID = nil
            }
            trip.gifts[giftIndex] = gift
            trip.updatedAt = Date()
            trips[tripIndex] = trip
            persist()
            showToast(hadLinkedExpense ? "Статус изменён, расход за подарок удалён" : "Статус подарка: \(status.title)", icon: status.icon)
        }
    }

    func confirmGiftExpense(giftID: UUID, amount: Double) {
        guard let prompt = giftExpensePrompt, let tripIndex = trips.firstIndex(where: { $0.id == prompt.tripID }),
              let giftIndex = trips[tripIndex].gifts.firstIndex(where: { $0.id == giftID }) else {
            giftExpensePrompt = nil
            return
        }
        var trip = trips[tripIndex]
        var gift = trip.gifts[giftIndex]
        let safeAmount = max(0, amount)
        if safeAmount > 0 {
            if let linked = gift.linkedExpenseID, let expenseIndex = trip.expenses.firstIndex(where: { $0.id == linked }) {
                trip.expenses[expenseIndex].amount = safeAmount
                trip.expenses[expenseIndex].title = "Подарок: \(gift.title) — \(gift.recipient)"
                trip.expenses[expenseIndex].date = Date()
            } else {
                let expense = Expense(
                    title: "Подарок: \(gift.title) — \(gift.recipient)",
                    amount: safeAmount,
                    category: .gifts,
                    date: Date(),
                    note: gift.shop,
                    source: .gift,
                    linkedGiftID: gift.id
                )
                trip.expenses.append(expense)
                gift.linkedExpenseID = expense.id
            }
        }
        trip.gifts[giftIndex] = gift
        trip.updatedAt = Date()
        trips[tripIndex] = trip
        giftExpensePrompt = nil
        persist()
        if safeAmount > 0 {
            showToast("Подарок добавлен в расходы: \(Money.format(safeAmount))", icon: "gift.fill")
        }
    }

    func declineGiftExpense() {
        giftExpensePrompt = nil
    }

    func deleteGift(tripID: UUID, giftID: UUID) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let giftIndex = trips[tripIndex].gifts.firstIndex(where: { $0.id == giftID }) else { return }
        let gift = trips[tripIndex].gifts[giftIndex]
        if let linked = gift.linkedExpenseID {
            trips[tripIndex].expenses.removeAll { $0.id == linked }
        }
        trips[tripIndex].gifts.remove(at: giftIndex)
        trips[tripIndex].updatedAt = Date()
        persist()
        showToast(gift.linkedExpenseID == nil ? "Подарок удалён" : "Подарок и связанный расход удалены", icon: "trash.fill")
    }

    // MARK: - Checklist

    func addChecklistItem(tripID: UUID, title: String) {
        guard let index = trips.firstIndex(where: { $0.id == tripID }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let nextOrder = (trips[index].checklist.map(\.sortOrder).max() ?? -1) + 1
        trips[index].checklist.append(ChecklistItem(title: trimmed, sortOrder: nextOrder))
        trips[index].updatedAt = Date()
        persist()
    }

    func toggleChecklistItem(tripID: UUID, itemID: UUID) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let itemIndex = trips[tripIndex].checklist.firstIndex(where: { $0.id == itemID }) else { return }
        trips[tripIndex].checklist[itemIndex].isDone.toggle()
        trips[tripIndex].updatedAt = Date()
        persist()
    }

    func updateChecklistItemTitle(tripID: UUID, itemID: UUID, title: String) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let itemIndex = trips[tripIndex].checklist.firstIndex(where: { $0.id == itemID }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        trips[tripIndex].checklist[itemIndex].title = trimmed
        trips[tripIndex].updatedAt = Date()
        persist()
    }

    func deleteChecklistItem(tripID: UUID, itemID: UUID) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return }
        trips[tripIndex].checklist.removeAll { $0.id == itemID }
        trips[tripIndex].updatedAt = Date()
        persist()
    }

    func moveChecklistItems(tripID: UUID, from source: IndexSet, to destination: Int) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return }
        var ordered = trips[tripIndex].sortedChecklist
        ordered.move(fromOffsets: source, toOffset: destination)
        for position in ordered.indices {
            ordered[position].sortOrder = position
        }
        trips[tripIndex].checklist = ordered
        trips[tripIndex].updatedAt = Date()
        persist()
    }

    func resetChecklist(tripID: UUID) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return }
        trips[tripIndex].checklist = ChecklistItem.defaults()
        trips[tripIndex].updatedAt = Date()
        persist()
        showToast("Список сборов сброшен", icon: "checklist")
    }

    // MARK: - Diary

    func saveDiaryEntry(
        tripID: UUID,
        existingID: UUID?,
        title: String,
        text: String,
        placeName: String,
        mood: DiaryMood,
        date: Date,
        newPhotoData: [Data],
        keptPhotoNames: [String]
    ) -> Bool {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty || !trimmedText.isEmpty else {
            showToast("Добавьте заголовок или текст записи", icon: "exclamationmark.triangle.fill")
            return false
        }
        let fallbackTitle = trimmedTitle.isEmpty ? "Запись от \(DateFormatters.dayShort.string(from: date))" : trimmedTitle
        let trimmedPlace = placeName.trimmingCharacters(in: .whitespacesAndNewlines)

        var trip = trips[tripIndex]
        let existingIndex = existingID.flatMap { id in trip.diary.firstIndex(where: { $0.id == id }) }
        let existing = existingIndex.map { trip.diary[$0] }
        let existingPhotos = Set(existing?.photoFileNames ?? [])
        let removedPhotos = (existing?.photoFileNames ?? []).filter { !keptPhotoNames.contains($0) }
        for name in removedPhotos { persistence.deletePhoto(named: name) }

        var finalPhotos = keptPhotoNames.filter { existingPhotos.contains($0) }
        for data in newPhotoData {
            if let name = try? persistence.savePhoto(data, tripID: tripID) {
                finalPhotos.append(name)
            }
        }

        if let existingIndex {
            trip.diary[existingIndex].title = fallbackTitle
            trip.diary[existingIndex].text = trimmedText
            trip.diary[existingIndex].placeName = trimmedPlace
            trip.diary[existingIndex].mood = mood
            trip.diary[existingIndex].date = date
            trip.diary[existingIndex].photoFileNames = finalPhotos
        } else {
            let entry = DiaryEntry(
                title: fallbackTitle,
                text: trimmedText,
                placeName: trimmedPlace,
                mood: mood,
                date: date,
                photoFileNames: finalPhotos
            )
            trip.diary.append(entry)
        }
        trip.updatedAt = Date()
        trips[tripIndex] = trip
        persist()
        showToast(existingIndex == nil ? "Запись добавлена в дневник" : "Запись обновлена", icon: "book.fill")
        return true
    }

    func deleteDiaryEntry(tripID: UUID, entryID: UUID) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let entry = trips[tripIndex].diary.first(where: { $0.id == entryID }) else { return }
        persistence.deletePhotos(named: entry.photoFileNames)
        trips[tripIndex].diary.removeAll { $0.id == entryID }
        trips[tripIndex].updatedAt = Date()
        persist()
        showToast("Запись удалена", icon: "trash.fill")
    }

    // MARK: - Walk plan & favorites

    @discardableResult
    func addPlaceToWalkPlan(tripID: UUID, place: Place) -> Bool {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return false }
        guard !trips[tripIndex].walkPlan.contains(where: { $0.placeID == place.id }) else {
            showToast("Место уже есть в плане прогулки", icon: "mappin.slash")
            return false
        }
        let nextOrder = (trips[tripIndex].walkPlan.map(\.sortOrder).max() ?? -1) + 1
        trips[tripIndex].walkPlan.append(WalkPlanStop(place: place, sortOrder: nextOrder))
        trips[tripIndex].updatedAt = Date()
        persist()
        showToast("Добавлено в прогулку: \(place.name)", icon: "figure.walk")
        return true
    }

    func removeWalkStop(tripID: UUID, stopID: UUID) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return }
        var stops = trips[tripIndex].sortedWalkPlan
        stops.removeAll { $0.id == stopID }
        for position in stops.indices { stops[position].sortOrder = position }
        trips[tripIndex].walkPlan = stops
        trips[tripIndex].updatedAt = Date()
        persist()
    }

    func toggleWalkStopVisited(tripID: UUID, stopID: UUID) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let stopIndex = trips[tripIndex].walkPlan.firstIndex(where: { $0.id == stopID }) else { return }
        trips[tripIndex].walkPlan[stopIndex].isVisited.toggle()
        trips[tripIndex].updatedAt = Date()
        persist()
    }

    func moveWalkStops(tripID: UUID, from source: IndexSet, to destination: Int) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return }
        var ordered = trips[tripIndex].sortedWalkPlan
        ordered.move(fromOffsets: source, toOffset: destination)
        for position in ordered.indices { ordered[position].sortOrder = position }
        trips[tripIndex].walkPlan = ordered
        trips[tripIndex].updatedAt = Date()
        persist()
    }

    func updateWalkStopNote(tripID: UUID, stopID: UUID, note: String) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }),
              let stopIndex = trips[tripIndex].walkPlan.firstIndex(where: { $0.id == stopID }) else { return }
        trips[tripIndex].walkPlan[stopIndex].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        trips[tripIndex].updatedAt = Date()
        persist()
    }

    func clearWalkPlan(tripID: UUID) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return }
        trips[tripIndex].walkPlan = []
        trips[tripIndex].updatedAt = Date()
        persist()
        showToast("План прогулки очищен", icon: "trash.fill")
    }

    func toggleFavoritePlace(tripID: UUID, place: Place) {
        guard let tripIndex = trips.firstIndex(where: { $0.id == tripID }) else { return }
        if let existing = trips[tripIndex].favoritePlaces.firstIndex(where: { $0.id == place.id }) {
            trips[tripIndex].favoritePlaces.remove(at: existing)
            showToast("Удалено из избранного", icon: "star.slash")
        } else {
            trips[tripIndex].favoritePlaces.append(place)
            showToast("Добавлено в избранное", icon: "star.fill")
        }
        trips[tripIndex].updatedAt = Date()
        persist()
    }

    func isFavoritePlace(tripID: UUID, placeID: String) -> Bool {
        guard let trip = trip(id: tripID) else { return false }
        return trip.favoritePlaces.contains(where: { $0.id == placeID })
    }

    func addPlaceToWalkPlanForActiveTrip(_ place: Place) {
        guard let tripID = activeTripID else {
            showToast("Сначала создайте поездку", icon: "exclamationmark.triangle.fill")
            return
        }
        addPlaceToWalkPlan(tripID: tripID, place: place)
    }

    func toggleFavoritePlaceForActiveTrip(_ place: Place) {
        guard let tripID = activeTripID else {
            showToast("Сначала создайте поездку", icon: "exclamationmark.triangle.fill")
            return
        }
        toggleFavoritePlace(tripID: tripID, place: place)
    }

    // MARK: - Custom stations

    /// Коды приходят только из выбранной пользователем станции официальной формы.
    /// Неизвестные координаты сохраняются как 0,0 и не используются как GPS-точка.
    func rememberOfficialStation(name: String, code: String, esr: String?) -> Station {
        if let existing = allStations.first(where: {
            !code.isEmpty ? $0.expressCode == code
                : ($0.expressCode.isEmpty && !(esr ?? "").isEmpty && $0.esrCode == esr)
        }) { return existing }
        let key = code.isEmpty ? "esr-\(esr ?? "")" : code
        let station = Station(id: "rw-\(key)", name: name, expressCode: code,
                              esrCode: esr, latitude: 0, longitude: 0, city: name, isCustom: true)
        customStations.append(station)
        persist()
        Task { [weak self] in
            guard let coordinate = await MapService.coordinateForStation(named: name),
                  let self, let index = self.customStations.firstIndex(where: { $0.id == station.id }) else { return }
            self.customStations[index].latitude = coordinate.latitude
            self.customStations[index].longitude = coordinate.longitude
            self.persist()
        }
        return station
    }

    func addCustomStation(from draft: StationDraft) -> Result<Station, StationValidationError> {
        switch draft.validate() {
        case .failure(let error):
            return .failure(error)
        case .success(let valid):
            let station = Station(
                id: "custom-\(UUID().uuidString.prefix(8).lowercased())",
                name: valid.name,
                shortName: valid.shortName,
                expressCode: valid.expressCode,
                esrCode: valid.esrCode,
                latitude: valid.latitude,
                longitude: valid.longitude,
                city: valid.city,
                isCustom: true
            )
            customStations.append(station)
            persist()
            showToast("Станция добавлена", icon: "mappin.circle.fill")
            return .success(station)
        }
    }

    func updateCustomStation(id: String, from draft: StationDraft) -> Result<Station, StationValidationError> {
        guard let index = customStations.firstIndex(where: { $0.id == id }), customStations[index].isCustom else {
            return .failure(.emptyName)
        }
        switch draft.validate() {
        case .failure(let error):
            return .failure(error)
        case .success(let valid):
            var station = customStations[index]
            station.name = valid.name
            station.shortName = valid.shortName
            station.city = valid.city
            station.expressCode = valid.expressCode
            station.esrCode = valid.esrCode
            station.latitude = valid.latitude
            station.longitude = valid.longitude
            customStations[index] = station
            persist()
            showToast("Станция обновлена", icon: "mappin.circle.fill")
            return .success(station)
        }
    }

    @discardableResult
    func deleteCustomStation(id: String) -> Bool {
        guard customStations.contains(where: { $0.id == id }) else { return false }
        let usedByTrip = trips.contains { trip in
            if trip.originStationID == id || trip.destinationStationID == id { return true }
            if let route = trip.selectedRoute {
                return route.allSegments.contains { $0.fromStationID == id || $0.toStationID == id }
            }
            return false
        }
        let usedBySchedule = schedule.segments.contains { $0.fromStationID == id || $0.toStationID == id }
        guard !usedByTrip, !usedBySchedule else {
            showToast("Станция используется в поездке или расписании и не может быть удалена", icon: "lock.fill")
            return false
        }
        customStations.removeAll { $0.id == id }
        persist()
        showToast("Станция удалена", icon: "trash.fill")
        return true
    }

    // MARK: - Backup / restore / reset

    func exportBackupData() throws -> Data {
        try PunktirJSON.encode(makePersistedState(), prettyPrinted: true)
    }

    func writeBackupFile() throws -> URL {
        let data = try exportBackupData()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = BelarusTime.timeZone
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let fileName = "Punktir-backup-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: url, options: [.atomic])
        return url
    }

    @discardableResult
    func importBackup(data: Data) -> String? {
        do {
            let decoded = try PunktirJSON.decode(PersistedState.self, from: data)
            guard decoded.schemaVersion <= 1 else {
                return "Файл создан более новой версией приложения (схема \(decoded.schemaVersion))."
            }
            var activeID = decoded.activeTripID
            if let id = activeID, !decoded.trips.contains(where: { $0.id == id }) {
                activeID = decoded.trips.first?.id
            }
            let normalizedSchedule = Self.normalizePersistedSchedule(decoded.schedule)
            let hadTrips = !trips.isEmpty

            isRestoring = true
            trips = decoded.trips.map { trip in
                var copy = trip
                copy.selectedRoute = trip.selectedRoute.map(SelectedRouteReconciler.cached)
                if copy.selectedRoute != nil, decoded.schedule?.parserRevision != ScheduleDataPolicy.parserRevision {
                    copy.scheduleWarning = "Маршрут сохранён старой версией. Загрузите расписание БЖД, чтобы проверить поезда."
                }
                return copy
            }
            activeTripID = activeID
            settings = decoded.settings
            customStations = decoded.customStations
            updateHistory = decoded.updateHistory
            onboardingCompleted = true
            schedule = normalizedSchedule ?? emptySnapshot
            if !hadTrips { selectedTab = .route }
            isRestoring = false

            persist()
            activateCurrentTripSideEffects(endingExistingActivities: true)
            showToast("Резервная копия импортирована: поездок \(trips.count)", icon: "square.and.arrow.down.fill")
            return nil
        } catch {
            return "Не удалось прочитать резервную копию: \(error.localizedDescription)"
        }
    }

    func resetAllData() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
        isRestoring = true
        trips = []
        activeTripID = nil
        settings = .default
        schedule = emptySnapshot
        customStations = []
        updateHistory = []
        onboardingCompleted = false
        selectedTab = .route
        refreshBanner = nil
        scheduleRefreshError = nil
        giftExpensePrompt = nil
        lastDeletedExpense = nil
        lastDeletedExpenseTripID = nil
        gps.stopTracking()
        isRestoring = false
        persistence.removeAll()
        liveActivityStatus = .inactive
        liveActivityMessage = nil
        plannedNotificationsCount = 0
        Task {
            await liveActivityService.endAll(immediately: true)
            await notificationService.cancelAllTripNotifications()
        }
        showToast("Все данные удалены", icon: "trash.fill")
    }

    // MARK: - Deep links

    /// `punktir://trip/<uuid>` открывает поездку на вкладке «В пути».
    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "punktir" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard url.host?.lowercased() == "trip", let raw = parts.first, let id = UUID(uuidString: raw) else { return }
        guard trips.contains(where: { $0.id == id }) else { return }
        activeTripID = id
        selectedTab = .journey
        persist()
        activateCurrentTripSideEffects(endingExistingActivities: true)
    }
}

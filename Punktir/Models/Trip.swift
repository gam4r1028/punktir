import Foundation

/// Ручные отметки пользователя. Они дополняют расписание и GPS, но не подменяют
/// фактические данные: приложение всегда показывает источник текущего этапа.
struct ManualTripProgress: Codable, Hashable {
    var confirmedStationID: String?
    var confirmedStationAt: Date?
    var startedAt: Date?
    var boardedOutboundAt: Date?
    var arrivedDestinationAt: Date?
    var cityStartedAt: Date?
    var cityEndedAt: Date?
    var returnStartedAt: Date?
    var boardedReturnAt: Date?
    var returnedHomeAt: Date?
}

struct Trip: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var originStationID: String
    var destinationStationID: String
    /// Необязательная станция пересадки для произвольного направления.
    var transferStationID: String? = nil
    var scheduleWarning: String? = nil
    /// Календарный день отправления туда (начало дня в Europe/Minsk).
    var outboundDate: Date
    /// Календарный день обратного отправления.
    var returnDate: Date
    var budgetTotal: Double
    var minimumTransferMinutes: Int
    var preferredReturnHour: Int
    var preferredReturnMinute: Int

    var phase: TripPhase
    var phaseChangedAt: Date
    var selectedRoute: RouteOption?
    var ticketPurchased: Bool
    var ticketsPurchasedAt: Date?
    var ticketPriceOverride: Double?
    var routeChangesCount: Int

    var expenses: [Expense]
    var gifts: [Gift]
    var checklist: [ChecklistItem]
    var diary: [DiaryEntry]
    var walkPlan: [WalkPlanStop]
    var favoritePlaces: [Place]
    var manual: ManualTripProgress

    var createdAt: Date
    var updatedAt: Date
    var completedAt: Date?

    init(
        id: UUID = UUID(),
        title: String,
        originStationID: String,
        destinationStationID: String,
        outboundDate: Date,
        returnDate: Date,
        budgetTotal: Double = 300,
        minimumTransferMinutes: Int = 20,
        preferredReturnHour: Int = 18,
        preferredReturnMinute: Int = 40,
        phase: TripPhase = .planning,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.originStationID = originStationID
        self.destinationStationID = destinationStationID
        self.outboundDate = BelarusTime.startOfDay(outboundDate)
        self.returnDate = max(BelarusTime.startOfDay(outboundDate), BelarusTime.startOfDay(returnDate))
        self.budgetTotal = max(0, budgetTotal)
        self.minimumTransferMinutes = max(5, minimumTransferMinutes)
        self.preferredReturnHour = preferredReturnHour
        self.preferredReturnMinute = preferredReturnMinute
        self.phase = phase
        self.phaseChangedAt = createdAt
        self.selectedRoute = nil
        self.ticketPurchased = false
        self.ticketsPurchasedAt = nil
        self.ticketPriceOverride = nil
        self.routeChangesCount = 0
        self.expenses = []
        self.gifts = []
        self.checklist = ChecklistItem.defaults()
        self.diary = []
        self.walkPlan = []
        self.favoritePlaces = []
        self.manual = ManualTripProgress()
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.completedAt = nil
    }

    // MARK: - Производные свойства

    var routeOutboundDate: Date? { selectedRoute?.outboundDeparture }
    var routeReturnDeparture: Date? { selectedRoute?.returnDeparture }
    var routeReturnArrival: Date? { selectedRoute?.returnArrival }

    var ticketExpense: Expense? {
        expenses.first { $0.source == .ticket }
    }

    var ticketAmount: Double {
        ticketExpense?.amount ?? 0
    }

    var hasSelectedRoute: Bool { selectedRoute != nil }

    var isCompleted: Bool { phase == .completed }

    var isEditablePlanning: Bool {
        phase == .planning || phase == .routeSelected
    }

    /// Поездка считается требующей подготовки, если билеты уже подтверждены.
    var needsPreparation: Bool {
        ticketPurchased && phase != .completed && phase != .planning && phase != .routeSelected
    }

    var visitedChecklistCount: Int { checklist.filter(\.isDone).count }

    var checklistProgress: Double {
        guard !checklist.isEmpty else { return 0 }
        return Double(visitedChecklistCount) / Double(checklist.count)
    }

    var plannedGiftsCost: Double {
        gifts.filter { $0.status.isPlannedSpend }.reduce(0) { $0 + $1.estimatedCost }
    }

    var boughtGiftsCount: Int { gifts.filter { $0.status == .bought }.count }

    var sortedChecklist: [ChecklistItem] {
        checklist.sorted { $0.sortOrder < $1.sortOrder }
    }

    var sortedWalkPlan: [WalkPlanStop] {
        walkPlan.sorted { $0.sortOrder < $1.sortOrder }
    }

    /// Следующее ожидаемое событие по расписанию — для компактных подсказок.
    var nextScheduledEvent: (title: String, date: Date)? {
        guard let route = selectedRoute else { return nil }
        let events: [(String, Date)] = [
            ("Отправление туда", route.outboundDeparture),
            ("Прибытие в город", route.outboundArrival),
            ("Обратный поезд", route.returnDeparture),
            ("Прибытие домой", route.returnArrival)
        ]
        return events.filter { $0.1 >= Date() }.min { $0.1 < $1.1 }.map { (title: $0.0, date: $0.1) }
    }
}

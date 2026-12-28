import Foundation
import CoreLocation
@testable import Punktir

// MARK: - Время

enum TestTime {
    /// Дата и время по Минску (UTC+3, без перехода на летнее время).
    static func minsk(_ dayKey: String, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
        guard let date = BelarusTime.date(fromDayKey: dayKey, hour: hour, minute: minute) else {
            fatalError("Не удалось собрать дату \(dayKey)")
        }
        return date.addingTimeInterval(TimeInterval(second))
    }
}

// MARK: - Станции

func makeStation(
    id: String,
    shortName: String,
    expressCode: String = "2100000",
    latitude: Double = 52.0,
    longitude: Double = 30.0,
    isCustom: Bool = false
) -> Station {
    Station(
        id: id,
        name: shortName,
        shortName: shortName,
        expressCode: expressCode,
        esrCode: nil,
        latitude: latitude,
        longitude: longitude,
        city: shortName,
        isCustom: isCustom
    )
}

/// Четыре станции сценария: Светлогорск, Жлобин, Калинковичи, Гомель.
func makeCoreStations() -> [Station] {
    [
        makeStation(id: "svetlogorsk", shortName: "Светлогорск", expressCode: "2100217", latitude: 52.630939, longitude: 29.7149888),
        makeStation(id: "zhlobin", shortName: "Жлобин", expressCode: "2100080", latitude: 52.8901755, longitude: 30.0367368),
        makeStation(id: "kalinkovichi", shortName: "Калинковичи", expressCode: "2100090", latitude: 52.1389775, longitude: 29.3134736),
        makeStation(id: "gomel", shortName: "Гомель", expressCode: "2100100", latitude: 52.4306959, longitude: 30.9907826)
    ]
}

// MARK: - Сегменты и снимки

func makeSegment(
    id: String,
    number: String,
    from: String,
    to: String,
    dayKey: String,
    departureHour: Int,
    departureMinute: Int,
    durationMinutes: Int,
    price: Double? = 10,
    seats: Int? = nil,
    seatsKnown: Bool = false,
    ticketSalesAllowed: Bool = true,
    trainType: TrainType = .regionalEconomy,
    dataStatus: DataStatus = .manual,
    dataMethod: DataOriginMethod = .bundled,
    fetchedAt: Date? = nil,
    sourceURL: String? = nil
) -> TrainSegment {
    let departure = TestTime.minsk(dayKey, departureHour, departureMinute)
    var fares: [FareOption] = []
    if let price {
        fares = [
            FareOption(
                name: "Полный",
                price: price,
                seats: seats,
                seatsKnown: seatsKnown,
                currency: "BYN"
            )
        ]
    }
    return TrainSegment(
        id: id,
        trainNumber: number,
        title: "Тестовый поезд №\(number)",
        fromStationID: from,
        toStationID: to,
        trainType: trainType,
        departure: departure,
        arrival: departure.addingTimeInterval(TimeInterval(durationMinutes * 60)),
        durationMinutes: durationMinutes,
        fares: fares,
        ticketSalesAllowed: ticketSalesAllowed,
        daysDescription: "Ежедневно",
        dataStatus: dataStatus,
        dataMethod: dataMethod,
        fetchedAt: fetchedAt,
        sourceURL: sourceURL
    )
}

func makeSnapshot(
    segments: [TrainSegment],
    status: DataStatus = .manual,
    method: DataOriginMethod = .bundled,
    fetchedAt: Date = TestTime.minsk("2026-12-27", 12, 0)
) -> ScheduleSnapshot {
    ScheduleSnapshot(
        schemaVersion: 1,
        source: "Тестовый снимок",
        sourceURL: "https://pass.rw.by/",
        status: status,
        method: method,
        fetchedAt: fetchedAt,
        note: "",
        segments: segments
    )
}

func pairKey(for segment: TrainSegment) -> SchedulePairKey {
    SchedulePairKey(
        fromStationID: segment.fromStationID,
        toStationID: segment.toStationID,
        dayKey: segment.dayKey
    )
}

func makeFetchResult(
    segments: [TrainSegment],
    attempted: Set<SchedulePairKey>,
    succeeded: Set<SchedulePairKey>,
    errors: [String] = [],
    fetchedAt: Date = TestTime.minsk("2026-12-28", 10, 0),
    anyChallenge: Bool = false
) -> BelZhDFetchResult {
    BelZhDFetchResult(
        segments: segments,
        attemptedPairs: attempted.count,
        succeededPairs: succeeded.count,
        failedPairs: attempted.subtracting(succeeded).count,
        successfulPairKeys: succeeded,
        attemptedPairKeys: attempted,
        errors: errors,
        fetchedAt: fetchedAt,
        anyChallenge: anyChallenge
    )
}

// MARK: - Сырые страницы парсера

func makeRawFare(
    name: String? = "Полный",
    price: Double? = 8.42,
    seats: Int? = nil,
    seatsKnown: Bool? = false,
    currency: String? = "BYN"
) -> RawParsedFare {
    RawParsedFare(name: name, price: price, seats: seats, seatsKnown: seatsKnown, currency: currency)
}

func makeRawRow(
    number: String = "642",
    trainType: String = "regional_economy",
    title: String = "Светлогорск — Гомель",
    dep: String = "06:45",
    arr: String = "07:50",
    from: String = "Светлогорск",
    to: String = "Гомель",
    durationMin: Int = 65,
    days: String = "Ежедневно",
    fares: [RawParsedFare] = [makeRawFare()],
    ticketSalesAllowed: Bool = true
) -> RawParsedRow {
    RawParsedRow(
        number: number,
        trainType: trainType,
        title: title,
        dep: dep,
        arr: arr,
        from: from,
        to: to,
        durationMin: durationMin,
        days: days,
        fares: fares,
        ticketSalesAllowed: ticketSalesAllowed
    )
}

func makeRawPage(
    id: String = "2026-12-29-svetlogorsk-gomel",
    status: Int? = 200,
    rows: [RawParsedRow] = [],
    notFound: Bool? = false,
    challenge: Bool? = nil,
    message: String? = nil
) -> RawParsedPage {
    RawParsedPage(
        id: id,
        status: status,
        rows: rows,
        notFound: notFound,
        challenge: challenge,
        message: message
    )
}

func makeFetchRequest(
    id: String = "2026-12-29-svetlogorsk-gomel",
    from: String = "svetlogorsk",
    to: String = "gomel",
    dayKey: String = "2026-12-29"
) -> RouteFetchRequest {
    RouteFetchRequest(
        id: id,
        fromStationID: from,
        toStationID: to,
        dayKey: dayKey,
        fromName: "Светлогорск",
        toName: "Гомель",
        fromExpressCode: "2100217",
        toExpressCode: "2100100",
        url: URL(string: "https://pass.rw.by/ru/route/?from=2100217&to=2100100&date=\(dayKey)")!
    )
}

// MARK: - Маршруты и поездки

/// Прямой маршрут туда и обратно:
/// №642 Светлогорск 06:45 → Гомель 07:50 (29 декабря),
/// №603 Гомель 18:40 → Светлогорск 22:00 (30 декабря).
func makeDirectRoute(
    dataStatus: DataStatus = .manual,
    dataMethod: DataOriginMethod = .bundled,
    outboundPrice: Double = 8.42,
    inboundPrice: Double = 9.10
) -> RouteOption {
    let outbound = makeSegment(
        id: "2026-12-29-642-svetlogorsk-gomel",
        number: "642",
        from: "svetlogorsk",
        to: "gomel",
        dayKey: "2026-12-29",
        departureHour: 6,
        departureMinute: 45,
        durationMinutes: 65,
        price: outboundPrice,
        dataStatus: dataStatus,
        dataMethod: dataMethod
    )
    let inbound = makeSegment(
        id: "2026-12-30-603-gomel-svetlogorsk",
        number: "603",
        from: "gomel",
        to: "svetlogorsk",
        dayKey: "2026-12-30",
        departureHour: 18,
        departureMinute: 40,
        durationMinutes: 200,
        price: inboundPrice,
        dataStatus: dataStatus,
        dataMethod: dataMethod
    )
    return RouteOption(
        id: "direct-round-trip",
        outbound: [outbound],
        inbound: [inbound],
        originStationID: "svetlogorsk",
        destinationStationID: "gomel",
        note: nil,
        previousPrice: nil
    )
}

/// Маршрут с пересадкой в Жлобине в обе стороны:
/// №642 06:45–07:30, №604 08:10–11:10 (29 декабря),
/// №603 18:40–21:55, №641 22:25–23:15 (30 декабря).
func makeTransferRoute(
    dataStatus: DataStatus = .manual,
    dataMethod: DataOriginMethod = .bundled
) -> RouteOption {
    let outboundFirst = makeSegment(
        id: "2026-12-29-642-svetlogorsk-zhlobin",
        number: "642",
        from: "svetlogorsk",
        to: "zhlobin",
        dayKey: "2026-12-29",
        departureHour: 6,
        departureMinute: 45,
        durationMinutes: 45,
        price: 4.20,
        dataStatus: dataStatus,
        dataMethod: dataMethod
    )
    let outboundSecond = makeSegment(
        id: "2026-12-29-604-zhlobin-gomel",
        number: "604",
        from: "zhlobin",
        to: "gomel",
        dayKey: "2026-12-29",
        departureHour: 8,
        departureMinute: 10,
        durationMinutes: 180,
        price: 7.80,
        dataStatus: dataStatus,
        dataMethod: dataMethod
    )
    let inboundFirst = makeSegment(
        id: "2026-12-30-603-gomel-zhlobin",
        number: "603",
        from: "gomel",
        to: "zhlobin",
        dayKey: "2026-12-30",
        departureHour: 18,
        departureMinute: 40,
        durationMinutes: 195,
        price: 7.60,
        dataStatus: dataStatus,
        dataMethod: dataMethod
    )
    let inboundSecond = makeSegment(
        id: "2026-12-30-641-zhlobin-svetlogorsk",
        number: "641",
        from: "zhlobin",
        to: "svetlogorsk",
        dayKey: "2026-12-30",
        departureHour: 22,
        departureMinute: 25,
        durationMinutes: 50,
        price: 4.10,
        dataStatus: dataStatus,
        dataMethod: dataMethod
    )
    return RouteOption(
        id: "transfer-round-trip",
        outbound: [outboundFirst, outboundSecond],
        inbound: [inboundFirst, inboundSecond],
        originStationID: "svetlogorsk",
        destinationStationID: "gomel",
        note: nil,
        previousPrice: nil
    )
}

func makeTrip(
    route: RouteOption? = nil,
    ticketPurchased: Bool = false,
    phase: TripPhase = .planning,
    budget: Double = 300
) -> Trip {
    var trip = Trip(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        title: "Светлогорск — Гомель",
        originStationID: "svetlogorsk",
        destinationStationID: "gomel",
        outboundDate: TestTime.minsk("2026-12-29"),
        returnDate: TestTime.minsk("2026-12-30"),
        budgetTotal: budget,
        createdAt: TestTime.minsk("2026-12-20", 12, 0)
    )
    trip.selectedRoute = route
    trip.ticketPurchased = ticketPurchased
    trip.phase = phase
    return trip
}

func makeQuery(
    outboundDate: Date = TestTime.minsk("2026-12-29"),
    returnDate: Date = TestTime.minsk("2026-12-30")
) -> SearchQuery {
    SearchQuery(
        originStationID: "svetlogorsk",
        destinationStationID: "gomel",
        outboundDate: outboundDate,
        returnDate: returnDate
    )
}

// MARK: - Места

func makePlace(
    id: String,
    name: String,
    category: PlaceCategory,
    latitude: Double,
    longitude: Double
) -> Place {
    Place(
        id: id,
        name: name,
        category: category,
        latitude: latitude,
        longitude: longitude,
        address: "Гомель, тестовая улица, 1",
        phone: nil,
        website: nil,
        rating: nil,
        openingHours: nil,
        note: ""
    )
}

// MARK: - Снимок для поиска маршрутов

/// Снимок из 8 сегментов:
/// - прямая пара: 642 Светлогорск 06:45 → Гомель 07:50 (8.42) и 603 Гомель 18:40 → Светлогорск 22:00 (9.10);
/// - через Жлобин: 642 06:45–07:30 (4.20) + 604 08:10–11:10 (7.80), обратно 603 18:40–21:55 (7.60) + 641 22:25–23:15 (4.10);
/// - через Калинковичи: 650 07:00–08:20 (4.00) + 651 09:10–11:00 (7.50), обратных плеч через Калинковичи нет.
func makeFullSearchSnapshot() -> ScheduleSnapshot {
    let segments: [TrainSegment] = [
        makeSegment(id: "2026-12-29-642-svetlogorsk-gomel", number: "642", from: "svetlogorsk", to: "gomel", dayKey: "2026-12-29", departureHour: 6, departureMinute: 45, durationMinutes: 65, price: 8.42, trainType: .interregionalEconomy),
        makeSegment(id: "2026-12-29-642-svetlogorsk-zhlobin", number: "642", from: "svetlogorsk", to: "zhlobin", dayKey: "2026-12-29", departureHour: 6, departureMinute: 45, durationMinutes: 45, price: 4.20),
        makeSegment(id: "2026-12-29-604-zhlobin-gomel", number: "604", from: "zhlobin", to: "gomel", dayKey: "2026-12-29", departureHour: 8, departureMinute: 10, durationMinutes: 180, price: 7.80),
        makeSegment(id: "2026-12-29-650-svetlogorsk-kalinkovichi", number: "650", from: "svetlogorsk", to: "kalinkovichi", dayKey: "2026-12-29", departureHour: 7, departureMinute: 0, durationMinutes: 80, price: 4.00),
        makeSegment(id: "2026-12-29-651-kalinkovichi-gomel", number: "651", from: "kalinkovichi", to: "gomel", dayKey: "2026-12-29", departureHour: 9, departureMinute: 10, durationMinutes: 110, price: 7.50),
        makeSegment(id: "2026-12-30-603-gomel-svetlogorsk", number: "603", from: "gomel", to: "svetlogorsk", dayKey: "2026-12-30", departureHour: 18, departureMinute: 40, durationMinutes: 200, price: 9.10, trainType: .interregionalEconomy),
        makeSegment(id: "2026-12-30-603-gomel-zhlobin", number: "603", from: "gomel", to: "zhlobin", dayKey: "2026-12-30", departureHour: 18, departureMinute: 40, durationMinutes: 195, price: 7.60),
        makeSegment(id: "2026-12-30-641-zhlobin-svetlogorsk", number: "641", from: "zhlobin", to: "svetlogorsk", dayKey: "2026-12-30", departureHour: 22, departureMinute: 25, durationMinutes: 50, price: 4.10)
    ]
    return makeSnapshot(segments: segments)
}

/// Цены вариантов в копейках — удобно сравнивать порядок без погрешности Double.
func cents(_ options: [RouteOption]) -> [Int] {
    options.map { Int((($0.pricedTotal ?? -1) * 100).rounded()) }
}

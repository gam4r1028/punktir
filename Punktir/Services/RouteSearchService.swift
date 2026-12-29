import Foundation

struct TimeWindow: Hashable {
    var earliestMinutes: Int?
    var latestMinutes: Int?

    func contains(_ date: Date) -> Bool {
        let value = BelarusTime.minutesOfDay(date)
        if let earliestMinutes, value < earliestMinutes { return false }
        if let latestMinutes, value > latestMinutes { return false }
        return true
    }
}

struct SearchQuery: Equatable {
    var originStationID: String
    var destinationStationID: String
    var outboundDate: Date
    var returnDate: Date
    var transferHub: TransferHub = .any
    var maxPrice: Double?
    var minCityMinutes: Int = 0
    var minTransferMinutes: Int = 20
    var maxTravelMinutes: Int?
    var outboundWindow = TimeWindow()
    var returnWindow = TimeWindow()
    /// Абсолютное ограничение на прибытие домой: начало дня возврата + N минут.
    /// Например, «домой до 21:00» — 21 * 60 минут от начала дня возврата.
    var returnArrivalDeadlineMinutesFromReturnDay: Int?
    var allowedTrainTypes: Set<TrainType> = Set(TrainType.allCases)
    var confirmedSeatsOnly: Bool = false

    var outboundDayKey: String { BelarusTime.dayKey(outboundDate) }
    var returnDayKey: String { BelarusTime.dayKey(returnDate) }

    func returnArrivalDeadline() -> Date? {
        guard let minutes = returnArrivalDeadlineMinutesFromReturnDay else { return nil }
        return BelarusTime.startOfDay(returnDate).addingTimeInterval(TimeInterval(minutes * 60))
    }
}

struct SearchResult: Equatable {
    var options: [RouteOption] = []
    var outboundLegsCount: Int = 0
    var inboundLegsCount: Int = 0
    var notes: [String] = []

    var isEmpty: Bool { options.isEmpty }
}

/// Детерминированный движок комбинирования сегментов. Не знает о сети и UI:
/// на вход получает снимок расписания и параметры поиска, на выходе — только
/// физически возможные комбинации «туда и обратно».
enum RouteSearchService {
    /// Узлы пересадок, для которых приложение умеет строить составные маршруты.
    static let hubStationIDs = ["zhlobin", "kalinkovichi"]
    static let maxOptions = 600

    static func search(snapshot: ScheduleSnapshot, query: SearchQuery) -> SearchResult {
        let usable = snapshot.segments.filter { segment in
            guard segment.isAvailableForSale else { return false }
            guard query.allowedTrainTypes.contains(segment.trainType) else { return false }
            if query.confirmedSeatsOnly, !segment.hasConfirmedSeats { return false }
            return true
        }

        let outboundLegs = buildLegs(
            segments: usable,
            origin: query.originStationID,
            destination: query.destinationStationID,
            dayKey: query.outboundDayKey,
            hub: query.transferHub,
            minTransferMinutes: query.minTransferMinutes
        )
        let inboundLegs = buildLegs(
            segments: usable,
            origin: query.destinationStationID,
            destination: query.originStationID,
            dayKey: query.returnDayKey,
            hub: query.transferHub,
            minTransferMinutes: query.minTransferMinutes
        )

        var result = SearchResult(outboundLegsCount: outboundLegs.count, inboundLegsCount: inboundLegs.count)
        if outboundLegs.isEmpty {
            result.notes.append("На \(DateFormatters.dayShort.string(from: query.outboundDate)) нет подходящих поездов туда.")
        }
        if inboundLegs.isEmpty {
            result.notes.append("На \(DateFormatters.dayShort.string(from: query.returnDate)) нет подходящих обратных поездов.")
        }
        guard !outboundLegs.isEmpty, !inboundLegs.isEmpty else { return result }

        let minCitySeconds = TimeInterval(max(0, query.minCityMinutes) * 60)
        let maxPrice = query.maxPrice
        let maxTravel = query.maxTravelMinutes
        let deadline = query.returnArrivalDeadline()
        var options: [RouteOption] = []
        var examined = 0

        for outbound in outboundLegs {
            guard let outDeparture = outbound.first?.departure,
                  let outArrival = outbound.last?.arrival,
                  query.outboundWindow.contains(outDeparture) else { continue }
            for inbound in inboundLegs {
                guard let backDeparture = inbound.first?.departure,
                      let backArrival = inbound.last?.arrival,
                      query.returnWindow.contains(backDeparture) else { continue }

                // Ключевое правило: нельзя вернуться раньше, чем прибыл, и нельзя
                // провести в городе меньше заданного времени.
                guard backDeparture.timeIntervalSince(outArrival) >= minCitySeconds else { continue }
                if let deadline, backArrival > deadline { continue }

                let candidate = RouteOption(
                    id: makeID(outbound: outbound, inbound: inbound),
                    outbound: outbound,
                    inbound: inbound,
                    originStationID: query.originStationID,
                    destinationStationID: query.destinationStationID
                )
                guard let total = candidate.pricedTotal else { continue }
                if let maxPrice, total > maxPrice + 0.0001 { continue }
                if let maxTravel, candidate.totalTravelMinutes > maxTravel { continue }
                options.append(candidate)
                examined += 1
                if options.count >= maxOptions { break }
            }
            if options.count >= maxOptions { break }
        }
        _ = examined
        result.options = sorted(options, by: .recommended, minTransferMinutes: query.minTransferMinutes)
        if result.options.isEmpty {
            result.notes.append("Комбинации не прошли фильтры цены, времени или запаса пересадки.")
        }
        return result
    }

    // MARK: - Построение плеч

    static func buildLegs(
        segments: [TrainSegment],
        origin: String,
        destination: String,
        dayKey: String,
        hub: TransferHub,
        minTransferMinutes: Int
    ) -> [[TrainSegment]] {
        precondition(minTransferMinutes >= 0, "Запас пересадки не может быть отрицательным")
        var legs: [[TrainSegment]] = []

        let directs = segments
            .filter { $0.fromStationID == origin && $0.toStationID == destination && $0.dayKey == dayKey }
            .sorted { $0.departure < $1.departure }

        switch hub {
        case .directOnly:
            legs = directs.map { [$0] }
        case .zhlobin, .kalinkovichi:
            let hubID = hub == .zhlobin ? "zhlobin" : "kalinkovichi"
            legs = connectingLegs(segments: segments, origin: origin, destination: destination, hubID: hubID, dayKey: dayKey, minTransferMinutes: minTransferMinutes)
        case .any:
            legs = directs.map { [$0] }
            let discoveredHubs = Set(segments.filter { $0.fromStationID == origin }.map(\.toStationID))
                .intersection(Set(segments.filter { $0.toStationID == destination }.map(\.fromStationID)))
            for hubID in discoveredHubs.sorted() where hubID != origin && hubID != destination {
                legs.append(contentsOf: connectingLegs(
                    segments: segments,
                    origin: origin,
                    destination: destination,
                    hubID: hubID,
                    dayKey: dayKey,
                    minTransferMinutes: minTransferMinutes
                ))
            }
        }
        return legs
    }

    private static func connectingLegs(
        segments: [TrainSegment],
        origin: String,
        destination: String,
        hubID: String,
        dayKey: String,
        minTransferMinutes: Int
    ) -> [[TrainSegment]] {
        guard hubID != origin, hubID != destination else { return [] }
        let firsts = segments
            .filter { $0.fromStationID == origin && $0.toStationID == hubID && $0.dayKey == dayKey }
            .sorted { $0.departure < $1.departure }
        let seconds = segments
            .filter { $0.fromStationID == hubID && $0.toStationID == destination && $0.dayKey == dayKey }
            .sorted { $0.departure < $1.departure }
        var legs: [[TrainSegment]] = []
        for first in firsts {
            for second in seconds {
                let layover = RouteOption.minutes(from: first.arrival, to: second.departure)
                guard layover >= minTransferMinutes, layover >= 0 else { continue }
                // Поезд не может «догнать» сам себя и уехать раньше прибытия первого.
                guard first.arrival <= second.departure else { continue }
                legs.append([first, second])
            }
        }
        return legs.sorted { ($0.first?.departure ?? .distantFuture) < ($1.first?.departure ?? .distantFuture) }
    }

    static func makeID(outbound: [TrainSegment], inbound: [TrainSegment]) -> String {
        let out = outbound.map(\.id).joined(separator: "+")
        let back = inbound.map(\.id).joined(separator: "+")
        return "\(out)||\(back)"
    }

    // MARK: - Сортировка и быстрые фильтры

    static func sorted(_ options: [RouteOption], by sort: RouteSort, minTransferMinutes: Int) -> [RouteOption] {
        func price(_ o: RouteOption) -> Double { o.pricedTotal ?? .greatestFiniteMagnitude }
        switch sort {
        case .recommended:
            return options.sorted { lhs, rhs in
                let lRisk = lhs.transferRisk(minimumMinutes: minTransferMinutes) == .comfortable ? 0 : 1
                let rRisk = rhs.transferRisk(minimumMinutes: minTransferMinutes) == .comfortable ? 0 : 1
                if lRisk != rRisk { return lRisk < rRisk }
                if lhs.transferCount != rhs.transferCount { return lhs.transferCount < rhs.transferCount }
                if price(lhs) != price(rhs) { return price(lhs) < price(rhs) }
                return lhs.totalTravelMinutes < rhs.totalTravelMinutes
            }
        case .fastest:
            return options.sorted { ($0.totalTravelMinutes, price($0)) < ($1.totalTravelMinutes, price($1)) }
        case .cheapest:
            return options.sorted { (price($0), $0.totalTravelMinutes) < (price($1), $1.totalTravelMinutes) }
        case .maxCityTime:
            return options.sorted { lhs, rhs in
                if lhs.cityStayMinutes != rhs.cityStayMinutes { return lhs.cityStayMinutes > rhs.cityStayMinutes }
                return price(lhs) < price(rhs)
            }
        case .earlyHome:
            return options.sorted { ($0.returnArrival, price($0)) < ($1.returnArrival, price($1)) }
        case .minTransfers:
            return options.sorted { ($0.transferCount, price($0)) < ($1.transferCount, price($1)) }
        }
    }

    /// Сравнение старого и нового снимков для баннера об изменениях и истории обновлений.
    static func diff(old: [TrainSegment], new: [TrainSegment]) -> (priceChanges: [PriceChange], scheduleChanges: Int) {
        let oldByID = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
        var changes: [PriceChange] = []
        var scheduleChanges = 0
        for segment in new {
            guard let previous = oldByID[segment.id] else { continue }
            if abs((previous.minPrice ?? -1) - (segment.minPrice ?? -1)) > 0.0001 {
                changes.append(PriceChange(
                    segmentID: segment.id,
                    trainNumber: segment.trainNumber,
                    routeDescription: "\(segment.fromStationID) → \(segment.toStationID)",
                    oldPrice: previous.minPrice,
                    newPrice: segment.minPrice
                ))
            }
            if previous.departure != segment.departure || previous.arrival != segment.arrival {
                scheduleChanges += 1
            }
        }
        return (changes, scheduleChanges)
    }
}

import Foundation

enum JourneyAction: String, CaseIterable, Identifiable, Hashable {
    case startOutbound
    case confirmOutboundTransfer
    case boardSecondOutbound
    case arriveDestination
    case startCity
    case leaveForStation
    case boardReturn
    case confirmReturnTransfer
    case boardSecondReturn
    case arriveHome

    var id: String { rawValue }

    var title: String {
        switch self {
        case .startOutbound: return "Я отправился"
        case .confirmOutboundTransfer: return "Я на станции пересадки"
        case .boardSecondOutbound: return "Я сел на следующий поезд"
        case .arriveDestination: return "Я прибыл в город"
        case .startCity: return "Я в городе"
        case .leaveForStation: return "Я выдвигаюсь на вокзал"
        case .boardReturn: return "Я сел на обратный поезд"
        case .confirmReturnTransfer: return "Я на станции пересадки"
        case .boardSecondReturn: return "Я сел на следующий поезд"
        case .arriveHome: return "Я дома"
        }
    }

    var icon: String {
        switch self {
        case .startOutbound: return "figure.walk.departure"
        case .confirmOutboundTransfer, .confirmReturnTransfer: return "mappin.and.ellipse"
        case .boardSecondOutbound, .boardSecondReturn, .boardReturn: return "tram.fill"
        case .arriveDestination: return "building.2.fill"
        case .startCity: return "map.fill"
        case .leaveForStation: return "clock.badge.exclamationmark.fill"
        case .arriveHome: return "house.fill"
        }
    }
}

struct JourneyEvent: Equatable {
    var title: String
    var subtitle: String
    var date: Date
    var icon: String
}

/// Детерминированный «мозг» сопровождения поездки. Объединяет расписание,
/// ручные отметки и время, но не зависит от UI, GPS или ActivityKit.
enum JourneyEngine {
    /// Сколько времени после прибытия приложение остаётся в фазе «Прибытие»,
    /// прежде чем автоматически перейти в «В городе».
    static let arrivalGrace: TimeInterval = 10 * 60
    /// За сколько минут до обратного поезда начинается фаза «Пора возвращаться».
    static let returnPreparationLead: TimeInterval = 60 * 60

    // MARK: - Phase derivation

    static func phase(for trip: Trip, now: Date = Date()) -> TripPhase {
        guard let route = trip.selectedRoute, !route.outbound.isEmpty, !route.inbound.isEmpty else {
            return trip.phase
        }
        guard trip.ticketPurchased else {
            // До подтверждения билетов фазы планирования не меняются автоматически.
            return trip.phase
        }
        if trip.phase == .completed || trip.manual.returnedHomeAt != nil { return .completed }

        let outbound = route.outbound
        let inbound = route.inbound
        guard let firstOutbound = outbound.first, let lastOutbound = outbound.last,
              let firstInbound = inbound.first, let lastInbound = inbound.last else {
            return trip.phase
        }
        let manual = trip.manual

        // 1. Обратная дорога и завершение.
        if now >= lastInbound.arrival { return .completed }
        let returnStarted = manual.returnStartedAt ?? (now >= firstInbound.departure ? firstInbound.departure : nil)
        if returnStarted != nil {
            if inbound.count > 1 {
                let firstReturnLeg = inbound[0]
                if manual.boardedReturnAt != nil { return .returnTrip }
                if now >= firstReturnLeg.arrival {
                    return now >= inbound[1].departure ? .returnTrip : .returnTransfer
                }
                if manual.confirmedStationID == firstReturnLeg.toStationID, manual.confirmedStationAt != nil {
                    return .returnTransfer
                }
                return .returnTrip
            }
            return .returnTrip
        }

        // 2. Подготовка к возвращению.
        let returnPrepStart = firstInbound.departure.addingTimeInterval(-returnPreparationLead)
        if now >= returnPrepStart || manual.cityEndedAt != nil {
            return .returnPreparation
        }

        // 3. Прибытие в город назначения.
        if let arrived = manual.arrivedDestinationAt {
            if manual.cityStartedAt != nil { return .inCity }
            return now < arrived.addingTimeInterval(arrivalGrace) ? .arrival : .inCity
        }
        if now >= lastOutbound.arrival {
            return now < lastOutbound.arrival.addingTimeInterval(arrivalGrace) ? .arrival : .inCity
        }
        if manual.cityStartedAt != nil { return .inCity }

        // 4. Дорога туда.
        if outbound.count > 1 {
            let firstLeg = outbound[0]
            if manual.boardedOutboundAt != nil { return .outbound }
            if manual.confirmedStationID == firstLeg.toStationID, manual.confirmedStationAt != nil {
                return .transfer
            }
            if now >= firstLeg.arrival {
                return now >= outbound[1].departure ? .outbound : .transfer
            }
            if now >= firstLeg.departure || manual.startedAt != nil { return .outbound }
            return .preparation
        }
        if now >= firstOutbound.departure || manual.startedAt != nil { return .outbound }
        return .preparation
    }

    // MARK: - Manual actions

    @discardableResult
    static func apply(_ action: JourneyAction, to trip: inout Trip, now: Date = Date()) -> TripPhase {
        guard let route = trip.selectedRoute else { return trip.phase }
        var manual = trip.manual
        switch action {
        case .startOutbound:
            manual.startedAt = manual.startedAt ?? now
        case .confirmOutboundTransfer:
            manual.confirmedStationID = route.outboundTransferStationID
            manual.confirmedStationAt = now
        case .boardSecondOutbound:
            manual.boardedOutboundAt = now
            manual.confirmedStationID = nil
            manual.confirmedStationAt = nil
        case .arriveDestination:
            manual.arrivedDestinationAt = now
            manual.confirmedStationID = nil
            manual.confirmedStationAt = nil
        case .startCity:
            manual.cityStartedAt = now
            manual.arrivedDestinationAt = manual.arrivedDestinationAt ?? now
        case .leaveForStation:
            manual.cityEndedAt = now
        case .boardReturn:
            manual.returnStartedAt = now
            manual.confirmedStationID = nil
            manual.confirmedStationAt = nil
        case .confirmReturnTransfer:
            manual.confirmedStationID = route.inboundTransferStationID
            manual.confirmedStationAt = now
        case .boardSecondReturn:
            manual.boardedReturnAt = now
            manual.confirmedStationID = nil
            manual.confirmedStationAt = nil
        case .arriveHome:
            manual.returnedHomeAt = now
        }
        trip.manual = manual
        let newPhase = phase(for: trip, now: now)
        if newPhase != trip.phase {
            trip.phase = newPhase
            trip.phaseChangedAt = now
        }
        if newPhase == .completed {
            trip.completedAt = trip.completedAt ?? now
        }
        return newPhase
    }

    /// Основное ручное действие для текущей фазы. Оно не заменяет автоматический
    /// переход по расписанию, а помогает, если пользователь хочет отметить событие раньше.
    static func primaryAction(for trip: Trip, phase: TripPhase) -> JourneyAction? {
        guard let route = trip.selectedRoute, trip.ticketPurchased else { return nil }
        switch phase {
        case .preparation:
            return .startOutbound
        case .outbound:
            if route.outbound.count > 1, trip.manual.boardedOutboundAt == nil {
                return .confirmOutboundTransfer
            }
            return .arriveDestination
        case .transfer:
            return .boardSecondOutbound
        case .arrival:
            return .startCity
        case .inCity:
            return .leaveForStation
        case .returnPreparation:
            return .boardReturn
        case .returnTrip:
            if route.inbound.count > 1, trip.manual.boardedReturnAt == nil {
                return .confirmReturnTransfer
            }
            return .arriveHome
        case .returnTransfer:
            return .boardSecondReturn
        case .planning, .routeSelected, .ticketsPurchased, .completed:
            return nil
        }
    }

    // MARK: - Timeline helpers

    /// Индекс активного (или ближайшего следующего) сегмента в `route.allSegments`.
    static func currentLegIndex(for trip: Trip, phase: TripPhase) -> Int? {
        guard let route = trip.selectedRoute else { return nil }
        let outbound = route.outbound
        let inbound = route.inbound
        switch phase {
        case .planning, .routeSelected, .ticketsPurchased, .preparation:
            return 0
        case .outbound:
            if outbound.count > 1, trip.manual.boardedOutboundAt != nil { return 1 }
            return 0
        case .transfer:
            return min(1, max(0, route.allSegments.count - 1))
        case .arrival, .inCity, .returnPreparation:
            return outbound.count < route.allSegments.count ? outbound.count : nil
        case .returnTrip:
            if inbound.count > 1, trip.manual.boardedReturnAt != nil { return outbound.count + 1 }
            return outbound.count
        case .returnTransfer:
            return outbound.count + 1 < route.allSegments.count ? outbound.count + 1 : nil
        case .completed:
            return nil
        }
    }

    /// Уникальная цепочка станций маршрута: origin → (пересадка туда) → destination →
    /// (пересадка обратно) → origin. Нужна для карты и GPS-сопоставления.
    static func routeChainStationIDs(for route: RouteOption) -> [String] {
        var ids: [String] = []
        func append(_ id: String) {
            if ids.last != id { ids.append(id) }
        }
        for segment in route.outbound { append(segment.fromStationID); append(segment.toStationID) }
        for segment in route.inbound { append(segment.fromStationID); append(segment.toStationID) }
        return ids
    }

    /// Ближайшее будущее событие поездки для обратного отсчёта.
    static func nextEvent(for trip: Trip, stations: [Station], phase: TripPhase? = nil, now: Date = Date()) -> JourneyEvent? {
        guard let route = trip.selectedRoute else { return nil }
        let current = phase ?? self.phase(for: trip, now: now)
        let name: (String) -> String = { id in stations.first(where: { $0.id == id })?.shortName ?? id }
        let origin = name(trip.originStationID)
        let destination = name(trip.destinationStationID)
        var events: [JourneyEvent] = []

        let outbound = route.outbound
        let inbound = route.inbound
        if let first = outbound.first {
            events.append(JourneyEvent(title: "Отправление из \(origin)", subtitle: "Поезд №\(first.trainNumber)", date: first.departure, icon: "tram.fill"))
        }
        if outbound.count > 1 {
            events.append(JourneyEvent(title: "Пересадка в \(name(outbound[0].toStationID))", subtitle: "Прибытие поезда №\(outbound[0].trainNumber)", date: outbound[0].arrival, icon: "arrow.triangle.swap"))
            events.append(JourneyEvent(title: "Следующий поезд из \(name(outbound[0].toStationID))", subtitle: "№\(outbound[1].trainNumber) до \(destination)", date: outbound[1].departure, icon: "tram.fill"))
        }
        if let last = outbound.last {
            events.append(JourneyEvent(title: "Прибытие в \(destination)", subtitle: "Поезд №\(last.trainNumber)", date: last.arrival, icon: "mappin.and.ellipse"))
            events.append(JourneyEvent(title: "Можно выходить в город", subtitle: "Поездка в городе", date: last.arrival.addingTimeInterval(arrivalGrace), icon: "building.2.fill"))
        }
        if let first = inbound.first {
            events.append(JourneyEvent(title: "Пора на вокзал", subtitle: "Обратный поезд №\(first.trainNumber) в \(DateFormatters.time.string(from: first.departure))", date: first.departure.addingTimeInterval(-returnPreparationLead), icon: "clock.badge.exclamationmark.fill"))
            events.append(JourneyEvent(title: "Обратный поезд", subtitle: "№\(first.trainNumber) из \(destination)", date: first.departure, icon: "tram.fill"))
        }
        if inbound.count > 1 {
            events.append(JourneyEvent(title: "Пересадка в \(name(inbound[0].toStationID))", subtitle: "Прибытие поезда №\(inbound[0].trainNumber)", date: inbound[0].arrival, icon: "arrow.triangle.swap"))
            events.append(JourneyEvent(title: "Следующий поезд из \(name(inbound[0].toStationID))", subtitle: "№\(inbound[1].trainNumber) до \(origin)", date: inbound[1].departure, icon: "tram.fill"))
        }
        if let last = inbound.last {
            events.append(JourneyEvent(title: "Прибытие домой", subtitle: "Поезд №\(last.trainNumber)", date: last.arrival, icon: "house.fill"))
        }

        // Для завершённой поездки и для события, которое уже прошло, показываем
        // только актуальные будущие пункты; в фазе «В городе» первым будет «Пора на вокзал».
        if current == .completed { return nil }
        return events.filter { $0.date > now.addingTimeInterval(1) }.min { $0.date < $1.date }
    }
}

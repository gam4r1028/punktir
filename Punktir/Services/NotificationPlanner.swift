import Foundation

enum NotificationKind: String, Codable, CaseIterable {
    case checkTicket
    case timeToLeave
    case departureSoon
    case stationBoarding
    case stationArrival
    case transferArrival
    case nextTrainSoon
    case returnReminder
    case returnSoon

    var categoryTitle: String {
        switch self {
        case .checkTicket: return "Проверка билетов"
        case .timeToLeave: return "Выход на вокзал"
        case .departureSoon: return "Скоро отправление"
        case .stationBoarding: return "Пора на вокзал"
        case .stationArrival: return "Прибытие на станцию"
        case .transferArrival: return "Прибытие на пересадку"
        case .nextTrainSoon: return "Следующий поезд"
        case .returnReminder: return "Возвращение на вокзал"
        case .returnSoon: return "Скоро обратный поезд"
        }
    }
}

struct PlannedNotification: Identifiable, Equatable {
    var id: String
    var kind: NotificationKind
    var title: String
    var body: String
    var date: Date
    var tripID: UUID? = nil

    var identifier: String { "\(NotificationService.identifierPrefix)\(id)" }
}

/// Чистый планировщик локальных напоминаний. Ничего не отправляет в сеть и не
/// создаёт уведомлений в прошлом. Все даты рассчитываются по расписанию поездки.
enum NotificationPlanner {
    static func plan(
        trip: Trip,
        stations: [Station],
        preferences: NotificationPreferences,
        now: Date = Date()
    ) -> [PlannedNotification] {
        guard let route = trip.selectedRoute else { return [] }

        func stationName(_ id: String) -> String {
            stations.first(where: { $0.id == id })?.shortName ?? id
        }

        let originName = stationName(trip.originStationID)
        let destinationName = stationName(trip.destinationStationID)
        let outbound = route.outbound
        let inbound = route.inbound
        guard let firstOutbound = outbound.first, let lastOutbound = outbound.last,
              let firstInbound = inbound.first, let lastInbound = inbound.last else { return [] }

        var items: [PlannedNotification] = []

        func add(_ kind: NotificationKind, suffix: String = "", title: String, body: String, date: Date) {
            items.append(PlannedNotification(
                id: "\(kind.rawValue)-\(suffix)-\(Int(date.timeIntervalSince1970))",
                kind: kind,
                title: title,
                body: body,
                date: date,
                tripID: trip.id
            ))
        }

        let firstDeparture = firstOutbound.departure
        if preferences.checkTicket {
            add(
                .checkTicket,
                title: "Проверьте билеты",
                body: "Поезд №\(firstOutbound.trainNumber) из \(originName) отправится в \(DateFormatters.time.string(from: firstDeparture)). Маршрут: \(routeSummary(route)).",
                date: firstDeparture.addingTimeInterval(-120 * 60)
            )
        }
        if preferences.timeToLeave {
            add(
                .timeToLeave,
                title: "Пора выходить на вокзал",
                body: "До поезда №\(firstOutbound.trainNumber) из \(originName) остался час. Проверьте сборы и дорогу до станции.",
                date: firstDeparture.addingTimeInterval(-60 * 60)
            )
        }
        if preferences.departureSoon {
            add(
                .departureSoon,
                title: "Скоро отправление",
                body: "Поезд №\(firstOutbound.trainNumber) \(originName) → \(outbound.count > 1 ? stationName(firstOutbound.toStationID) : destinationName) отправляется в \(DateFormatters.time.string(from: firstDeparture)).",
                date: firstDeparture.addingTimeInterval(-30 * 60)
            )
            add(
                .stationBoarding,
                title: "Пора на вокзал",
                body: "До поезда №\(firstOutbound.trainNumber) из \(originName) осталось 20 минут. Выходите к вокзалу и на платформу.",
                date: firstDeparture.addingTimeInterval(-20 * 60)
            )
        }

        if outbound.count > 1 {
            let hubName = stationName(outbound[0].toStationID)
            let firstArrival = outbound[0].arrival
            let nextDeparture = outbound[1].departure
            if preferences.transferArrival {
                add(
                    .transferArrival,
                    suffix: "out",
                    title: "Пересадка в \(hubName)",
                    body: "Поезд №\(outbound[0].trainNumber) прибывает в \(DateFormatters.time.string(from: firstArrival)). Следующий поезд №\(outbound[1].trainNumber) — в \(DateFormatters.time.string(from: nextDeparture)).",
                    date: firstArrival.addingTimeInterval(-5 * 60)
                )
            }
            if preferences.nextTrainSoon {
                add(
                    .nextTrainSoon,
                    suffix: "out",
                    title: "Следующий поезд через 15 минут",
                    body: "В \(hubName) поезд №\(outbound[1].trainNumber) до \(destinationName) отправится в \(DateFormatters.time.string(from: nextDeparture)).",
                    date: nextDeparture.addingTimeInterval(-15 * 60)
                )
            }
        }

        if preferences.stationArrival {
            let lastArrival = lastOutbound.arrival
            add(
                .stationArrival,
                suffix: "out",
                title: "Прибытие в \(destinationName)",
                body: "Поезд №\(lastOutbound.trainNumber) прибывает в \(DateFormatters.time.string(from: lastArrival)). Хорошей поездки!",
                date: lastArrival
            )
        }

        let returnDeparture = firstInbound.departure
        if preferences.returnSoon {
            add(
                .returnSoon,
                title: "Скоро обратный поезд",
                body: "Поезд №\(firstInbound.trainNumber) из \(destinationName) отправится в \(DateFormatters.time.string(from: returnDeparture)).",
                date: returnDeparture.addingTimeInterval(-30 * 60)
            )
            if !preferences.timeToReturn || !preferences.sortedReturnReminderMinutes.contains(20) {
                add(
                    .stationBoarding,
                    suffix: "back",
                    title: "Пора на вокзал",
                    body: "До обратного поезда №\(firstInbound.trainNumber) осталось 20 минут. Вокзал: \(destinationName).",
                    date: returnDeparture.addingTimeInterval(-20 * 60)
                )
            }
        }
        if preferences.timeToReturn {
            for minutes in preferences.sortedReturnReminderMinutes {
                add(
                    .returnReminder,
                    suffix: "\(minutes)",
                    title: "Пора возвращаться на вокзал",
                    body: "До обратного поезда №\(firstInbound.trainNumber) осталось \(DurationFormat.short(minutes: minutes)). Вокзал: \(destinationName).",
                    date: returnDeparture.addingTimeInterval(TimeInterval(-minutes * 60))
                )
            }
        }

        if inbound.count > 1 {
            let hubName = stationName(inbound[0].toStationID)
            if preferences.transferArrival {
                add(
                    .transferArrival,
                    suffix: "back",
                    title: "Пересадка в \(hubName)",
                    body: "Поезд №\(inbound[0].trainNumber) прибывает в \(DateFormatters.time.string(from: inbound[0].arrival)). Следующий поезд №\(inbound[1].trainNumber) — в \(DateFormatters.time.string(from: inbound[1].departure)).",
                    date: inbound[0].arrival.addingTimeInterval(-5 * 60)
                )
            }
            if preferences.nextTrainSoon {
                add(
                    .nextTrainSoon,
                    suffix: "back",
                    title: "Следующий поезд через 15 минут",
                    body: "В \(hubName) поезд №\(inbound[1].trainNumber) до \(originName) отправится в \(DateFormatters.time.string(from: inbound[1].departure)).",
                    date: inbound[1].departure.addingTimeInterval(-15 * 60)
                )
            }
        }

        if preferences.stationArrival {
            add(
                .stationArrival,
                suffix: "back",
                title: "Вы вернулись домой",
                body: "Поезд №\(lastInbound.trainNumber) прибывает в \(originName) в \(DateFormatters.time.string(from: lastInbound.arrival)). Поездка завершена.",
                date: lastInbound.arrival
            )
        }

        // Только будущие события и без дублей идентификаторов.
        var seen = Set<String>()
        let threshold = now.addingTimeInterval(2)
        return items
            .filter { $0.date > threshold && $0.date.timeIntervalSince(now) < 30 * 24 * 60 * 60 }
            .sorted { $0.date < $1.date }
            .filter { seen.insert($0.id).inserted }
    }

    static func routeSummary(_ route: RouteOption) -> String {
        func legText(_ leg: TrainSegment) -> String {
            "№\(leg.trainNumber) \(DateFormatters.time.string(from: leg.departure))–\(DateFormatters.time.string(from: leg.arrival))"
        }
        return (route.outbound.map(legText) + route.inbound.map(legText)).joined(separator: ", ")
    }
}

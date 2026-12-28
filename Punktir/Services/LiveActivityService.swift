import Foundation
import ActivityKit

enum LiveActivityStatus: Equatable {
    case inactive
    case active
    case disabled
    case unavailable
    case error(String)

    var title: String {
        switch self {
        case .inactive: return "Live Activity не запущена"
        case .active: return "Live Activity активна"
        case .disabled: return "Live Activity выключена в настройках"
        case .unavailable: return "Live Activity недоступна на этом устройстве"
        case .error(let message): return "Ошибка Live Activity: \(message)"
        }
    }
}

struct LiveActivitySyncResult: Equatable {
    var status: LiveActivityStatus
    var activityID: String?
    var message: String?
}

/// Чистая сборка содержимого Live Activity из тех же моделей `Trip` и `TripPhase`,
/// что использует основной интерфейс. Благодаря этому экран блокировки и
/// Dynamic Island всегда показывают согласованный этап поездки.
enum TripActivityContentBuilder {
    static func attributes(for trip: Trip, stations: [Station]) -> TripActivityAttributes {
        let origin = stations.first(where: { $0.id == trip.originStationID })?.shortName ?? "Отправление"
        let destination = stations.first(where: { $0.id == trip.destinationStationID })?.shortName ?? "Назначение"
        return TripActivityAttributes(
            tripID: trip.id.uuidString,
            tripTitle: trip.title,
            originName: origin,
            destinationName: destination,
            outboundDate: trip.outboundDate,
            returnDate: trip.returnDate
        )
    }

    static func shouldAccompany(_ trip: Trip) -> Bool {
        trip.ticketPurchased && trip.phase.isAccompanied
    }

    static func content(
        for trip: Trip,
        stations: [Station],
        phase: TripPhase? = nil,
        now: Date = Date(),
        gpsText: String = "GPS не активен"
    ) -> TripActivityAttributes.ContentState {
        let current = phase ?? trip.phase
        let route = trip.selectedRoute
        let event = JourneyEngine.nextEvent(for: trip, stations: stations, phase: current, now: now)
        let legIndex = JourneyEngine.currentLegIndex(for: trip, phase: current)
        let legLabel: String
        if let route, let legIndex, route.allSegments.indices.contains(legIndex) {
            let leg = route.allSegments[legIndex]
            let direction = legIndex < route.outbound.count ? "Туда" : "Обратно"
            legLabel = "\(direction) · поезд №\(leg.trainNumber)"
        } else {
            legLabel = current == .completed ? "Поездка завершена" : "Пунктир"
        }

        let routeSummary: String
        if let route {
            let outNumbers = route.outbound.map { "№\($0.trainNumber)" }.joined(separator: " + ")
            routeSummary = "\(outNumbers) · \(DateFormatters.time.string(from: route.outboundDeparture))–\(DateFormatters.time.string(from: route.returnArrival))"
        } else {
            routeSummary = "Маршрут не выбран"
        }

        let countdownTitle: String
        switch current {
        case .planning, .routeSelected, .ticketsPurchased, .preparation: countdownTitle = "До отправления"
        case .outbound: countdownTitle = "До следующей станции"
        case .transfer: countdownTitle = "До следующего поезда"
        case .arrival: countdownTitle = "Вы прибыли"
        case .inCity: countdownTitle = "До возвращения на вокзал"
        case .returnPreparation: countdownTitle = "До обратного поезда"
        case .returnTrip: countdownTitle = "До следующей станции"
        case .returnTransfer: countdownTitle = "До следующего поезда"
        case .completed: countdownTitle = "Поездка завершена"
        }

        var progress: Double = 0
        if current == .completed {
            progress = 1
        } else if let route {
            let start = route.outboundDeparture
            let end = route.returnArrival
            let total = end.timeIntervalSince(start)
            if total > 0 {
                progress = min(1, max(0, now.timeIntervalSince(start) / total))
            }
        }

        return TripActivityAttributes.ContentState(
            phaseRaw: current.rawValue,
            phaseTitle: current.title,
            phaseSymbol: current.icon,
            routeSummary: routeSummary,
            statusLine: current.explanatoryText,
            nextStopName: event?.title ?? (current == .completed ? "Поездка в архиве" : "Нет ближайших событий"),
            nextStopTime: event?.date,
            countdownTitle: countdownTitle,
            countdownDate: current == .completed ? nil : event?.date,
            legLabel: legLabel,
            progress: progress,
            isLiveData: route?.dataStatus == .live,
            gpsStateText: gpsText,
            updatedAt: now,
            returnDate: route?.returnDeparture
        )
    }

    static func staleDate(for trip: Trip, now: Date = Date()) -> Date {
        let minutes = trip.selectedRoute?.dataStatus == .live ? 20.0 : 60.0
        return now.addingTimeInterval(minutes * 60)
    }
}

/// Управляет жизненным циклом Live Activity. Все вызовы ActivityKit выполняются
/// на главном акторе; сервис не запускает активности для симулятора поездки.
@MainActor
final class LiveActivityService {
    func sync(
        trip: Trip,
        stations: [Station],
        enabled: Bool,
        autoStart: Bool,
        endBehavior: LiveActivityEndBehavior,
        gpsText: String = "GPS не активен",
        now: Date = Date()
    ) async -> LiveActivitySyncResult {
        let matching = Activity<TripActivityAttributes>.activities.filter { $0.attributes.tripID == trip.id.uuidString }

        guard enabled else {
            for activity in matching {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return LiveActivitySyncResult(status: .disabled, activityID: nil, message: nil)
        }

        let authorization = ActivityAuthorizationInfo()
        guard authorization.areActivitiesEnabled else {
            return LiveActivitySyncResult(status: .unavailable, activityID: matching.first?.id, message: "Live Activity отключены в системных настройках.")
        }

        let state = TripActivityContentBuilder.content(for: trip, stations: stations, now: now, gpsText: gpsText)

        guard TripActivityContentBuilder.shouldAccompany(trip) else {
            if !matching.isEmpty {
                let dismissal: ActivityUIDismissalPolicy
                switch endBehavior {
                case .immediate: dismissal = .immediate
                case .afterFifteenMinutes: dismissal = .after(Date().addingTimeInterval(15 * 60))
                }
                let endContent = ActivityContent(state: state, staleDate: now)
                for activity in matching {
                    await activity.end(endContent, dismissalPolicy: dismissal)
                }
            }
            return LiveActivitySyncResult(status: .inactive, activityID: nil, message: nil)
        }

        let stale = TripActivityContentBuilder.staleDate(for: trip, now: now)
        let activityContent = ActivityContent(state: state, staleDate: stale)

        if let existing = matching.first {
            await existing.update(activityContent)
            return LiveActivitySyncResult(status: .active, activityID: existing.id, message: nil)
        }

        guard autoStart else {
            return LiveActivitySyncResult(status: .inactive, activityID: nil, message: "Автозапуск Live Activity выключен.")
        }

        do {
            let attributes = TripActivityContentBuilder.attributes(for: trip, stations: stations)
            let activity = try Activity.request(attributes: attributes, content: activityContent, pushType: nil)
            return LiveActivitySyncResult(status: .active, activityID: activity.id, message: nil)
        } catch {
            return LiveActivitySyncResult(status: .error(error.localizedDescription), activityID: nil, message: error.localizedDescription)
        }
    }

    func endAll(immediately: Bool = true) async {
        for activity in Activity<TripActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: immediately ? .immediate : .after(Date().addingTimeInterval(15 * 60)))
        }
    }

    func activeTripIDs() -> [String] {
        Activity<TripActivityAttributes>.activities.map { $0.attributes.tripID }
    }
}

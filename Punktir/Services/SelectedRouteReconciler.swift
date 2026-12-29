import Foundation

enum SelectedRouteReconciler {
    struct Result {
        var route: RouteOption
        var warning: String?
    }

    static func cached(_ route: RouteOption) -> RouteOption {
        var copy = route
        func cache(_ segment: TrainSegment) -> TrainSegment {
            var value = segment
            if value.dataStatus == .live { value.dataStatus = .cached }
            return value
        }
        copy.outbound = route.outbound.map(cache)
        copy.inbound = route.inbound.map(cache)
        return copy
    }

    static func reconcile(_ route: RouteOption, with result: BelZhDFetchResult,
                          minimumTransferMinutes: Int) -> Result {
        let fresh = Dictionary(result.segments.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        var missing = false
        var timesChanged = false
        func update(_ old: TrainSegment) -> TrainSegment {
            let key = SchedulePairKey(fromStationID: old.fromStationID, toStationID: old.toStationID, dayKey: old.dayKey)
            guard result.attemptedPairKeys.contains(key) else { return old }
            if result.successfulPairKeys.contains(key), let new = fresh[old.id] {
                timesChanged = timesChanged || old.departure != new.departure || old.arrival != new.arrival
                return new
            }
            if result.successfulPairKeys.contains(key) { missing = true }
            var copy = old
            if copy.dataStatus == .live { copy.dataStatus = .cached }
            return copy
        }
        var copy = route
        copy.outbound = route.outbound.map(update)
        copy.inbound = route.inbound.map(update)
        func connects(_ legs: [TrainSegment]) -> Bool {
            zip(legs, legs.dropFirst()).allSatisfy { pair in
                pair.1.departure.timeIntervalSince(pair.0.arrival) >= Double(minimumTransferMinutes * 60)
            }
        }
        if !connects(copy.outbound) || !connects(copy.inbound) || copy.returnDeparture < copy.outboundArrival {
            return Result(route: cached(route), warning: "Расписание изменилось: пересадка больше не подходит. Проверьте билеты на БЖД.")
        }
        let warning: String?
        if missing { warning = "Выбранный поезд не найден в свежем расписании. Проверьте билеты на БЖД." }
        else if timesChanged { warning = "Время поездов изменилось. Напоминания обновлены — проверьте расписание." }
        else { warning = nil }
        return Result(route: copy, warning: warning)
    }
}

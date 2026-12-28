import Foundation

struct TripStats: Equatable {
    var budgetTotal: Double
    var spent: Double
    var planned: Double
    var remaining: Double
    var tickets: Double
    var ticketPriceDelta: Double?
    var giftsBought: Int
    var giftsTotal: Int
    var checklistDone: Int
    var checklistTotal: Int
    var diaryCount: Int
    var photoCount: Int
    var walkStops: Int
    var walkVisited: Int
    var routeChanges: Int
    var isCompleted: Bool
}

/// Текстовая сводка для отправки близким. Формируется только из реальных данных
/// поездки, без вымышленных рейтингов, мест и цен.
enum SummaryTextBuilder {
    static func stats(for trip: Trip) -> TripStats {
        let budget = BudgetService.summary(for: trip)
        var delta: Double?
        if let expected = trip.selectedRoute?.pricedTotal, trip.ticketPurchased {
            delta = trip.ticketAmount - expected
        }
        return TripStats(
            budgetTotal: budget.total,
            spent: budget.spent,
            planned: budget.planned,
            remaining: budget.remaining,
            tickets: trip.ticketAmount,
            ticketPriceDelta: delta,
            giftsBought: trip.gifts.filter { $0.status == .bought }.count,
            giftsTotal: trip.gifts.count,
            checklistDone: trip.visitedChecklistCount,
            checklistTotal: trip.checklist.count,
            diaryCount: trip.diary.count,
            photoCount: trip.diary.reduce(0) { $0 + $1.photoFilesCount },
            walkStops: trip.walkPlan.count,
            walkVisited: trip.walkPlan.filter(\.isVisited).count,
            routeChanges: trip.routeChangesCount,
            isCompleted: trip.isCompleted
        )
    }

    static func text(for trip: Trip, stations: [Station], now: Date = Date()) -> String {
        let stats = stats(for: trip)
        let stationName: (String) -> String = { id in
            stations.first(where: { $0.id == id })?.shortName ?? id
        }
        var lines: [String] = []
        lines.append("Пунктир — сводка поездки")
        lines.append(trip.title)
        lines.append("Туда: \(DateFormatters.dayWithWeekday.string(from: trip.outboundDate)), обратно: \(DateFormatters.dayWithWeekday.string(from: trip.returnDate))")
        lines.append("Этап: \(trip.phase.title)")
        if let route = trip.selectedRoute {
            let legs = (route.outbound + route.inbound).map { segment -> String in
                let from = stationName(segment.fromStationID)
                let to = stationName(segment.toStationID)
                return "№\(segment.trainNumber) \(from) \(DateFormatters.time.string(from: segment.departure)) → \(to) \(DateFormatters.time.string(from: segment.arrival))"
            }
            lines.append("Маршрут: " + legs.joined(separator: "; "))
            lines.append("Время в пути: \(DurationFormat.short(minutes: route.totalTravelMinutes)); в городе: \(DurationFormat.short(minutes: route.cityStayMinutes))")
            if let price = route.pricedTotal {
                lines.append("Стоимость билетов по расписанию: \(Money.format(price))")
            }
        } else {
            lines.append("Маршрут ещё не выбран.")
        }
        lines.append("")
        lines.append("Бюджет")
        lines.append("• Запланировано: \(Money.format(stats.budgetTotal))")
        lines.append("• Потрачено: \(Money.format(stats.spent))")
        lines.append("• В пути и подарках: \(Money.format(stats.tickets))")
        if stats.planned > 0 {
            lines.append("• Запланированные подарки: \(Money.format(stats.planned))")
        }
        lines.append(stats.remaining < 0 ? "• Перерасход: \(Money.format(-stats.remaining))" : "• Осталось: \(Money.format(stats.remaining))")
        if let delta = stats.ticketPriceDelta, abs(delta) >= 0.005 {
            lines.append("• Отклонение от цены расписания: \(Money.signed(delta))")
        }
        let byCategory = BudgetService.totalsByCategory(trip)
        if !byCategory.isEmpty {
            lines.append("")
            lines.append("Расходы по категориям")
            for item in byCategory {
                lines.append("• \(item.category.title): \(Money.format(item.amount))")
            }
        }
        if stats.giftsTotal > 0 {
            lines.append("")
            lines.append("Подарки: куплено \(stats.giftsBought) из \(stats.giftsTotal)")
            for gift in trip.gifts {
                lines.append("• \(gift.recipient) — \(gift.title): \(Money.format(gift.estimatedCost)), \(gift.status.title.lowercased())")
            }
        }
        if stats.checklistTotal > 0 {
            lines.append("")
            lines.append("Сборы: \(stats.checklistDone) из \(stats.checklistTotal) пунктов готовы")
            let remaining = trip.sortedChecklist.filter { !$0.isDone }.map(\.title)
            if !remaining.isEmpty {
                lines.append("Осталось: " + remaining.joined(separator: ", "))
            }
        }
        if stats.diaryCount > 0 {
            lines.append("")
            lines.append("Дневник: \(stats.diaryCount) записей, \(stats.photoCount) фото")
        }
        if stats.walkStops > 0 {
            lines.append("Прогулка: \(stats.walkStops) мест, посещено \(stats.walkVisited)")
        }
        if stats.routeChanges > 0 {
            lines.append("Маршрут менялся: \(stats.routeChanges) раз")
        }
        lines.append("")
        lines.append("Сформировано в приложении «Пунктир» \(DateFormatters.full.string(from: now)).")
        lines.append("Приложение не покупает билеты и не является официальным сервисом БЖД; проверяйте расписание и билеты на pass.rw.by.")
        return lines.joined(separator: "\n")
    }
}

private extension DiaryEntry {
    var photoFilesCount: Int { photoFileNames.count }
}

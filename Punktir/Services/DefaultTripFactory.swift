import Foundation

enum DefaultTripFactory {
    /// Сценарий из брифа: 29 или 30 декабря 2026 года. Если приложение запущено
    /// позже, предлагаются ближайшие будущие даты, чтобы не создавать поездку в прошлом.
    static func suggestedDates(now: Date = Date()) -> (outbound: Date, returnDate: Date) {
        if let dec29 = BelarusTime.date(fromDayKey: "2026-12-29"),
           let dec30 = BelarusTime.date(fromDayKey: "2026-12-30"),
           BelarusTime.startOfDay(now) <= dec29 {
            return (dec29, dec30)
        }
        let tomorrow = BelarusTime.addingDays(1, to: BelarusTime.startOfDay(now))
        return (tomorrow, BelarusTime.addingDays(1, to: tomorrow))
    }

    static func suggested(settings: AppSettings, now: Date = Date()) -> Trip {
        let dates = suggestedDates(now: now)
        return Trip(
            title: "Светлогорск — Гомель",
            originStationID: settings.defaultOriginStationID,
            destinationStationID: settings.defaultDestinationStationID,
            outboundDate: dates.outbound,
            returnDate: dates.returnDate,
            budgetTotal: settings.defaultBudget,
            minimumTransferMinutes: settings.minimumTransferMinutes,
            preferredReturnHour: settings.preferredReturnHour,
            preferredReturnMinute: settings.preferredReturnMinute
        )
    }
}

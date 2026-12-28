import XCTest
@testable import Punktir

final class NotificationPlannerTests: XCTestCase {
    private let stations = makeCoreStations()
    private let defaultNow = TestTime.minsk("2026-12-28", 12, 0)

    // MARK: - Полный план для маршрута с пересадками

    func testDefaultPlanForTransferTripHasExpectedItemsInOrder() {
        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .preparation)
        let plan = NotificationPlanner.plan(
            trip: trip,
            stations: stations,
            preferences: NotificationPreferences(),
            now: defaultNow
        )

        let expected: [(kind: NotificationKind, date: Date, title: String, body: String)] = [
            (.checkTicket, TestTime.minsk("2026-12-29", 4, 45), "Проверьте билеты",
             "Поезд №642 из Светлогорск отправится в 06:45. Маршрут: №642 06:45–07:30, №604 08:10–11:10, №603 18:40–21:55, №641 22:25–23:15."),
            (.timeToLeave, TestTime.minsk("2026-12-29", 5, 45), "Пора выходить на вокзал",
             "До поезда №642 из Светлогорск остался час. Проверьте сборы и дорогу до станции."),
            (.departureSoon, TestTime.minsk("2026-12-29", 6, 15), "Скоро отправление",
             "Поезд №642 Светлогорск → Жлобин отправляется в 06:45."),
            (.stationBoarding, TestTime.minsk("2026-12-29", 6, 25), "Пора на вокзал",
             "До поезда №642 из Светлогорск осталось 20 минут. Выходите к вокзалу и на платформу."),
            (.transferArrival, TestTime.minsk("2026-12-29", 7, 25), "Пересадка в Жлобин",
             "Поезд №642 прибывает в 07:30. Следующий поезд №604 — в 08:10."),
            (.nextTrainSoon, TestTime.minsk("2026-12-29", 7, 55), "Следующий поезд через 15 минут",
             "В Жлобин поезд №604 до Гомель отправится в 08:10."),
            (.stationArrival, TestTime.minsk("2026-12-29", 11, 10), "Прибытие в Гомель",
             "Поезд №604 прибывает в 11:10. Хорошей поездки!"),
            (.returnReminder, TestTime.minsk("2026-12-30", 17, 10), "Пора возвращаться на вокзал",
             "До обратного поезда №603 осталось 1 ч 30 мин. Вокзал: Гомель."),
            (.returnReminder, TestTime.minsk("2026-12-30", 17, 55), "Пора возвращаться на вокзал",
             "До обратного поезда №603 осталось 45 мин. Вокзал: Гомель."),
            (.returnSoon, TestTime.minsk("2026-12-30", 18, 10), "Скоро обратный поезд",
             "Поезд №603 из Гомель отправится в 18:40."),
            (.returnReminder, TestTime.minsk("2026-12-30", 18, 20), "Пора возвращаться на вокзал",
             "До обратного поезда №603 осталось 20 мин. Вокзал: Гомель."),
            (.transferArrival, TestTime.minsk("2026-12-30", 21, 50), "Пересадка в Жлобин",
             "Поезд №603 прибывает в 21:55. Следующий поезд №641 — в 22:25."),
            (.nextTrainSoon, TestTime.minsk("2026-12-30", 22, 10), "Следующий поезд через 15 минут",
             "В Жлобин поезд №641 до Светлогорск отправится в 22:25."),
            (.stationArrival, TestTime.minsk("2026-12-30", 23, 15), "Вы вернулись домой",
             "Поезд №641 прибывает в Светлогорск в 23:15. Поездка завершена.")
        ]

        XCTAssertEqual(plan.count, expected.count, "Всего 14 напоминаний при настройках по умолчанию")
        guard plan.count == expected.count else { return }
        for index in expected.indices {
            let item = plan[index]
            let sample = expected[index]
            XCTAssertEqual(item.kind, sample.kind, "Элемент \(index): тип")
            XCTAssertEqual(item.date, sample.date, "Элемент \(index): дата")
            XCTAssertEqual(item.title, sample.title, "Элемент \(index): заголовок")
            XCTAssertEqual(item.body, sample.body, "Элемент \(index): текст")
        }

        let dates = plan.map(\.date)
        XCTAssertEqual(dates, dates.sorted(), "План отсортирован по времени")
        XCTAssertEqual(Set(plan.map(\.identifier)).count, plan.count, "Идентификаторы уникальны")

        let checkTicketID = "punktir.trip.checkTicket--\(Int(TestTime.minsk("2026-12-29", 4, 45).timeIntervalSince1970))"
        XCTAssertEqual(plan[0].identifier, checkTicketID)
        XCTAssertTrue(plan[0].identifier.hasPrefix("punktir.trip."))
        XCTAssertTrue(plan[0].identifier.hasPrefix(NotificationService.identifierPrefix))

        let reminderID = "punktir.trip.returnReminder-90-\(Int(TestTime.minsk("2026-12-30", 17, 10).timeIntervalSince1970))"
        XCTAssertEqual(plan[7].identifier, reminderID)
        XCTAssertEqual(plan[11].identifier, "punktir.trip.transferArrival-back-\(Int(TestTime.minsk("2026-12-30", 21, 50).timeIntervalSince1970))")
    }

    func testOnlyFutureNotificationsWithinThirtyDaysAreReturned() {
        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .preparation)
        let preferences = NotificationPreferences()

        let atMorning = NotificationPlanner.plan(
            trip: trip,
            stations: stations,
            preferences: preferences,
            now: TestTime.minsk("2026-12-29", 8, 0)
        )
        XCTAssertEqual(atMorning.count, 8, "Шесть утренних напоминаний уже в прошлом")
        XCTAssertEqual(atMorning.first?.kind, .stationArrival)
        XCTAssertEqual(atMorning.first?.date, TestTime.minsk("2026-12-29", 11, 10))
        XCTAssertEqual(atMorning.last?.kind, .stationArrival)
        XCTAssertEqual(atMorning.last?.date, TestTime.minsk("2026-12-30", 23, 15))
        XCTAssertEqual(atMorning.map(\.date), atMorning.map(\.date).sorted())

        let tooFar = NotificationPlanner.plan(
            trip: trip,
            stations: stations,
            preferences: preferences,
            now: TestTime.minsk("2026-11-01", 12, 0)
        )
        XCTAssertTrue(tooFar.isEmpty, "Напоминания дальше 30 дней вперёд не планируются")

        let afterTrip = NotificationPlanner.plan(
            trip: trip,
            stations: stations,
            preferences: preferences,
            now: TestTime.minsk("2026-12-31", 0, 0)
        )
        XCTAssertTrue(afterTrip.isEmpty)
    }

    // MARK: - Настройки

    func testDisabledCategoriesAreOmitted() {
        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .preparation)
        var preferences = NotificationPreferences()
        preferences.checkTicket = false
        preferences.timeToLeave = false
        preferences.departureSoon = false
        preferences.transferArrival = false
        preferences.nextTrainSoon = false
        preferences.stationArrival = false

        let onlyReturn = NotificationPlanner.plan(trip: trip, stations: stations, preferences: preferences, now: defaultNow)
        XCTAssertEqual(onlyReturn.map(\.kind), [.returnReminder, .returnReminder, .returnSoon, .returnReminder])
        XCTAssertEqual(onlyReturn.map(\.date), [
            TestTime.minsk("2026-12-30", 17, 10),
            TestTime.minsk("2026-12-30", 17, 55),
            TestTime.minsk("2026-12-30", 18, 10),
            TestTime.minsk("2026-12-30", 18, 20)
        ])

        preferences.timeToReturn = false
        preferences.returnSoon = false
        let none = NotificationPlanner.plan(trip: trip, stations: stations, preferences: preferences, now: defaultNow)
        XCTAssertTrue(none.isEmpty)
    }

    func testCustomReturnReminderMinutesAreValidatedSortedAndDeduplicated() {
        var preferences = NotificationPreferences()
        preferences.checkTicket = false
        preferences.timeToLeave = false
        preferences.departureSoon = false
        preferences.transferArrival = false
        preferences.nextTrainSoon = false
        preferences.stationArrival = false
        preferences.returnSoon = false
        preferences.returnReminderMinutes = [10, 90, 10, 0, -15, 400, 60]

        XCTAssertEqual(preferences.sortedReturnReminderMinutes, [90, 60, 10], "Только 1…360 минут, без дублей, по убыванию")

        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .preparation)
        let plan = NotificationPlanner.plan(trip: trip, stations: stations, preferences: preferences, now: defaultNow)

        XCTAssertEqual(plan.map(\.kind), [.returnReminder, .returnReminder, .returnReminder])
        XCTAssertEqual(plan.map(\.date), [
            TestTime.minsk("2026-12-30", 17, 10),
            TestTime.minsk("2026-12-30", 17, 40),
            TestTime.minsk("2026-12-30", 18, 30)
        ])
        XCTAssertEqual(plan.map(\.identifier), [
            "punktir.trip.returnReminder-90-\(Int(TestTime.minsk("2026-12-30", 17, 10).timeIntervalSince1970))",
            "punktir.trip.returnReminder-60-\(Int(TestTime.minsk("2026-12-30", 17, 40).timeIntervalSince1970))",
            "punktir.trip.returnReminder-10-\(Int(TestTime.minsk("2026-12-30", 18, 30).timeIntervalSince1970))"
        ])
        XCTAssertEqual(plan.map(\.body), [
            "До обратного поезда №603 осталось 1 ч 30 мин. Вокзал: Гомель.",
            "До обратного поезда №603 осталось 1 ч. Вокзал: Гомель.",
            "До обратного поезда №603 осталось 10 мин. Вокзал: Гомель."
        ])
    }

    // MARK: - Прямой маршрут

    func testDirectRoutePlanHasNoTransferNotifications() {
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation)
        let plan = NotificationPlanner.plan(
            trip: trip,
            stations: stations,
            preferences: NotificationPreferences(),
            now: defaultNow
        )

        XCTAssertEqual(plan.count, 10)
        XCTAssertFalse(plan.contains { $0.kind == .transferArrival || $0.kind == .nextTrainSoon })
        XCTAssertEqual(plan.map(\.kind), [
            .checkTicket, .timeToLeave, .departureSoon, .stationBoarding, .stationArrival,
            .returnReminder, .returnReminder, .returnSoon, .returnReminder,
            .stationArrival
        ])
        XCTAssertEqual(plan.map(\.date), [
            TestTime.minsk("2026-12-29", 4, 45),
            TestTime.minsk("2026-12-29", 5, 45),
            TestTime.minsk("2026-12-29", 6, 15),
            TestTime.minsk("2026-12-29", 6, 25),
            TestTime.minsk("2026-12-29", 7, 50),
            TestTime.minsk("2026-12-30", 17, 10),
            TestTime.minsk("2026-12-30", 17, 55),
            TestTime.minsk("2026-12-30", 18, 10),
            TestTime.minsk("2026-12-30", 18, 20),
            TestTime.minsk("2026-12-30", 22, 0)
        ])
        // Для прямого маршрута в тексте отправления указан конечный город, а не пересадка.
        XCTAssertEqual(plan[2].body, "Поезд №642 Светлогорск → Гомель отправляется в 06:45.")
        XCTAssertEqual(plan[3].kind, .stationBoarding)
        XCTAssertEqual(plan[3].title, "Пора на вокзал")
        XCTAssertEqual(plan[3].body, "До поезда №642 из Светлогорск осталось 20 минут. Выходите к вокзалу и на платформу.")
        XCTAssertEqual(plan[4].title, "Прибытие в Гомель")
        XCTAssertEqual(plan[4].body, "Поезд №642 прибывает в 07:50. Хорошей поездки!")
        XCTAssertEqual(plan[9].title, "Вы вернулись домой")
        XCTAssertEqual(plan[9].body, "Поезд №603 прибывает в Светлогорск в 22:00. Поездка завершена.")
    }

    func testPlanIsEmptyWithoutRouteOrLegs() {
        let preferences = NotificationPreferences()
        XCTAssertTrue(NotificationPlanner.plan(
            trip: makeTrip(phase: .planning),
            stations: stations,
            preferences: preferences,
            now: defaultNow
        ).isEmpty)

        var trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .preparation)
        var route = makeTransferRoute()
        route.inbound = []
        trip.selectedRoute = route
        XCTAssertTrue(NotificationPlanner.plan(trip: trip, stations: stations, preferences: preferences, now: defaultNow).isEmpty)
    }

    func testRouteSummaryFormatsEveryLeg() {
        XCTAssertEqual(
            NotificationPlanner.routeSummary(makeTransferRoute()),
            "№642 06:45–07:30, №604 08:10–11:10, №603 18:40–21:55, №641 22:25–23:15"
        )
        XCTAssertEqual(
            NotificationPlanner.routeSummary(makeDirectRoute()),
            "№642 06:45–07:50, №603 18:40–22:00"
        )
    }
}

import XCTest
@testable import Punktir

final class SummaryTextBuilderTests: XCTestCase {
    private let stations = makeCoreStations()
    private let now = TestTime.minsk("2026-12-28", 12, 0)

    private func makeEmptyTrip() -> Trip {
        makeTrip(budget: 300)
    }

    /// Поездка со всеми видами данных для проверки полного текста сводки.
    private func makeRichTrip() -> Trip {
        let giftExpenseID = UUID(uuidString: "00000000-0000-0000-0000-0000000000E1")!
        let linkedGiftID = UUID(uuidString: "00000000-0000-0000-0000-0000000000E2")!
        let place = makePlace(id: "p1", name: "Парк", category: .park, latitude: 52.43, longitude: 30.99)
        let secondPlace = makePlace(id: "p2", name: "Кафе", category: .cafe, latitude: 52.431, longitude: 30.991)
        let thirdPlace = makePlace(id: "p3", name: "Дворец", category: .sight, latitude: 52.432, longitude: 30.992)

        var trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .completed, budget: 300)
        trip.title = "Светлогорск — Гомель"
        trip.routeChangesCount = 2
        trip.expenses = [
            Expense(title: "Билеты", amount: 25.00, category: .tickets, date: TestTime.minsk("2026-12-21", 10, 0), source: .ticket),
            Expense(title: "Обед", amount: 12.30, category: .food, date: TestTime.minsk("2026-12-29", 13, 0), source: .manual),
            Expense(id: giftExpenseID, title: "Подарок маме", amount: 20.00, category: .gifts, date: TestTime.minsk("2026-12-23", 15, 0), source: .gift, linkedGiftID: linkedGiftID),
            Expense(title: "Автобус", amount: 5.50, category: .transport, date: TestTime.minsk("2026-12-29", 12, 0), source: .manual)
        ]
        trip.gifts = [
            Gift(recipient: "Мама", title: "Шарф", estimatedCost: 60, status: .bought),
            Gift(recipient: "Папа", title: "Кружка", estimatedCost: 50, status: .planned),
            Gift(recipient: "Сестра", title: "Наушники", estimatedCost: 30, status: .needToBuy),
            Gift(recipient: "Друг", title: "Книга", estimatedCost: 40, status: .planned, linkedExpenseID: giftExpenseID)
        ]
        // Пункты намеренно перемешаны: в сводке остаток идёт по sortOrder.
        trip.checklist = [
            ChecklistItem(title: "Термос", isDone: false, sortOrder: 2),
            ChecklistItem(title: "Паспорт", isDone: true, sortOrder: 0),
            ChecklistItem(title: "Зарядка", isDone: false, sortOrder: 1)
        ]
        trip.diary = [
            DiaryEntry(title: "День первый", text: "Приехали", photoFileNames: ["a.jpg", "b.jpg"]),
            DiaryEntry(title: "День второй", text: "Гуляли", photoFileNames: ["c.jpg"])
        ]
        trip.walkPlan = [
            WalkPlanStop(place: place, isVisited: true, sortOrder: 0),
            WalkPlanStop(place: secondPlace, isVisited: false, sortOrder: 1),
            WalkPlanStop(place: thirdPlace, isVisited: true, sortOrder: 2)
        ]
        return trip
    }

    // MARK: - Статистика

    func testStatsForEmptyTrip() {
        let stats = SummaryTextBuilder.stats(for: makeEmptyTrip())
        XCTAssertEqual(stats.budgetTotal, 300)
        XCTAssertEqual(stats.spent, 0)
        XCTAssertEqual(stats.planned, 0)
        XCTAssertEqual(stats.remaining, 300)
        XCTAssertEqual(stats.tickets, 0)
        XCTAssertEqual(stats.giftsBought, 0)
        XCTAssertEqual(stats.giftsTotal, 0)
        XCTAssertEqual(stats.checklistDone, 0)
        XCTAssertEqual(stats.checklistTotal, 9, "Стандартный чек-лист из 9 пунктов")
        XCTAssertEqual(stats.diaryCount, 0)
        XCTAssertEqual(stats.photoCount, 0)
        XCTAssertEqual(stats.walkStops, 0)
        XCTAssertEqual(stats.walkVisited, 0)
        XCTAssertEqual(stats.routeChanges, 0)
        XCTAssertFalse(stats.isCompleted)
        XCTAssertNil(stats.ticketPriceDelta, "Без маршрута и билетов отклонение не считается")
    }

    func testStatsForRichTrip() {
        let trip = makeRichTrip()
        let stats = SummaryTextBuilder.stats(for: trip)
        XCTAssertEqual(stats.budgetTotal, 300)
        XCTAssertEqual(stats.spent, 62.80, accuracy: 0.0001)
        XCTAssertEqual(stats.planned, 80, accuracy: 0.0001, "Только подарки planned/needToBuy без связанного расхода")
        XCTAssertEqual(stats.remaining, 237.20, accuracy: 0.0001)
        XCTAssertEqual(stats.tickets, 25.00, accuracy: 0.0001, "Сумма расхода с источником «билеты»")
        XCTAssertEqual(try XCTUnwrap(stats.ticketPriceDelta), 1.30, accuracy: 0.0001, "25,00 − 23,70 по расписанию")
        XCTAssertEqual(stats.giftsBought, 1)
        XCTAssertEqual(stats.giftsTotal, 4)
        XCTAssertEqual(stats.checklistDone, 1)
        XCTAssertEqual(stats.checklistTotal, 3)
        XCTAssertEqual(stats.diaryCount, 2)
        XCTAssertEqual(stats.photoCount, 3, "Сумма фото по всем записям дневника")
        XCTAssertEqual(stats.walkStops, 3)
        XCTAssertEqual(stats.walkVisited, 2)
        XCTAssertEqual(stats.routeChanges, 2)
        XCTAssertTrue(stats.isCompleted)
    }

    // MARK: - Пустая поездка

    func testTextForEmptyTripHasHonestLines() {
        let trip = makeEmptyTrip()
        let text = SummaryTextBuilder.text(for: trip, stations: stations, now: now)
        let lines = text.components(separatedBy: "\n")

        let expected: [String] = [
            "Пунктир — сводка поездки",
            "Светлогорск — Гомель",
            "Туда: \(DateFormatters.dayWithWeekday.string(from: trip.outboundDate)), обратно: \(DateFormatters.dayWithWeekday.string(from: trip.returnDate))",
            "Этап: Планирование",
            "Маршрут ещё не выбран.",
            "",
            "Бюджет",
            "• Запланировано: 300,00 BYN",
            "• Потрачено: 0,00 BYN",
            "• В пути и подарках: 0,00 BYN",
            "• Осталось: 300,00 BYN",
            "",
            "Сборы: 0 из 9 пунктов готовы",
            "Осталось: Паспорт, Билеты, Телефон, Наушники, Зарядное устройство, Повербанк, Вода, Деньги, Личные вещи",
            "",
            "Сформировано в приложении «Пунктир» \(DateFormatters.full.string(from: now)).",
            "Приложение не покупает билеты и не является официальным сервисом БЖД; проверяйте расписание и билеты на pass.rw.by."
        ]
        XCTAssertEqual(lines, expected)
    }

    // MARK: - Полная поездка

    func testTextForRichTripContainsRouteBudgetGiftsDiaryWalkAndNotes() {
        let trip = makeRichTrip()
        let text = SummaryTextBuilder.text(for: trip, stations: stations, now: now)
        let lines = text.components(separatedBy: "\n")

        let expected: [String] = [
            "Пунктир — сводка поездки",
            "Светлогорск — Гомель",
            "Туда: \(DateFormatters.dayWithWeekday.string(from: trip.outboundDate)), обратно: \(DateFormatters.dayWithWeekday.string(from: trip.returnDate))",
            "Этап: Поездка завершена",
            "Маршрут: №642 Светлогорск 06:45 → Жлобин 07:30; №604 Жлобин 08:10 → Гомель 11:10; №603 Гомель 18:40 → Жлобин 21:55; №641 Жлобин 22:25 → Светлогорск 23:15",
            "Время в пути: 9 ч; в городе: 1 д 7 ч",
            "Стоимость билетов по расписанию: 23,70 BYN",
            "",
            "Бюджет",
            "• Запланировано: 300,00 BYN",
            "• Потрачено: 62,80 BYN",
            "• В пути и подарках: 25,00 BYN",
            "• Запланированные подарки: 80,00 BYN",
            "• Осталось: 237,20 BYN",
            "• Отклонение от цены расписания: +1,30 BYN",
            "",
            "Расходы по категориям",
            "• Билеты: 25,00 BYN",
            "• Подарки: 20,00 BYN",
            "• Еда: 12,30 BYN",
            "• Транспорт: 5,50 BYN",
            "",
            "Подарки: куплено 1 из 4",
            "• Мама — Шарф: 60,00 BYN, куплено",
            "• Папа — Кружка: 50,00 BYN, запланировано",
            "• Сестра — Наушники: 30,00 BYN, нужно купить",
            "• Друг — Книга: 40,00 BYN, запланировано",
            "",
            "Сборы: 1 из 3 пунктов готовы",
            "Осталось: Зарядка, Термос",
            "",
            "Дневник: 2 записей, 3 фото",
            "Прогулка: 3 мест, посещено 2",
            "Маршрут менялся: 2 раз",
            "",
            "Сформировано в приложении «Пунктир» \(DateFormatters.full.string(from: now)).",
            "Приложение не покупает билеты и не является официальным сервисом БЖД; проверяйте расписание и билеты на pass.rw.by."
        ]
        XCTAssertEqual(lines, expected)
    }

    func testDirectRouteTextUsesStationNamesAndTimes() {
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .ticketsPurchased, budget: 300)
        let text = SummaryTextBuilder.text(for: trip, stations: stations, now: now)
        let lines = text.components(separatedBy: "\n")

        XCTAssertTrue(lines.contains("Этап: Билеты куплены"))
        XCTAssertTrue(lines.contains("Маршрут: №642 Светлогорск 06:45 → Гомель 07:50; №603 Гомель 18:40 → Светлогорск 22:00"))
        XCTAssertTrue(lines.contains("Время в пути: 4 ч 25 мин; в городе: 1 д 10 ч"))
        XCTAssertTrue(lines.contains("Стоимость билетов по расписанию: 17,52 BYN"))
        XCTAssertTrue(lines.contains("• Осталось: 300,00 BYN"))
        XCTAssertTrue(
            lines.contains("• Отклонение от цены расписания: −17,52 BYN"),
            "Билеты отмечены купленными, но расход не внесён — отклонение честно отрицательное"
        )
    }

    // MARK: - Перерасход и отклонение от цены

    func testOverBudgetAndNegativeDeviation() {
        var trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation, budget: 100)
        trip.expenses = [
            Expense(title: "Билеты", amount: 15.00, category: .tickets, date: TestTime.minsk("2026-12-21", 10, 0), source: .ticket),
            Expense(title: "Сувениры", amount: 100.00, category: .other, date: TestTime.minsk("2026-12-29", 12, 0), source: .manual)
        ]

        let stats = SummaryTextBuilder.stats(for: trip)
        XCTAssertEqual(stats.spent, 115, accuracy: 0.0001)
        XCTAssertEqual(stats.remaining, -15, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(stats.ticketPriceDelta), -2.52, accuracy: 0.0001)

        let text = SummaryTextBuilder.text(for: trip, stations: stations, now: now)
        let lines = text.components(separatedBy: "\n")
        XCTAssertTrue(lines.contains("• Потрачено: 115,00 BYN"))
        XCTAssertTrue(lines.contains("• Перерасход: 15,00 BYN"))
        XCTAssertFalse(lines.contains { $0.hasPrefix("• Осталось:") }, "Вместо остатка показывается перерасход")
        XCTAssertTrue(lines.contains("• Отклонение от цены расписания: −2,52 BYN"), "Отрицательное отклонение использует типографский минус")
        XCTAssertFalse(lines.contains { $0.hasPrefix("• Запланированные подарки:") }, "Нулевые планы не выводятся")
        XCTAssertTrue(lines.contains("• Прочее: 100,00 BYN"))
        XCTAssertTrue(lines.contains("• Билеты: 15,00 BYN"))
    }

    func testSmallDeviationIsHidden() throws {
        var trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation, budget: 300)
        trip.expenses = [
            Expense(title: "Билеты", amount: 17.524, category: .tickets, date: TestTime.minsk("2026-12-21", 10, 0), source: .ticket)
        ]
        let smallDelta = try XCTUnwrap(SummaryTextBuilder.stats(for: trip).ticketPriceDelta)
        XCTAssertEqual(smallDelta, 0.004, accuracy: 1e-9)
        XCTAssertFalse(
            SummaryTextBuilder.text(for: trip, stations: stations, now: now).contains("Отклонение от цены расписания"),
            "Отклонение меньше половины копейки не выводится"
        )

        trip.expenses = [
            Expense(title: "Билеты", amount: 17.50, category: .tickets, date: TestTime.minsk("2026-12-21", 10, 0), source: .ticket)
        ]
        XCTAssertTrue(
            SummaryTextBuilder.text(for: trip, stations: stations, now: now).contains("• Отклонение от цены расписания: −0,02 BYN")
        )
    }

    func testDeltaRequiresPurchasedTicketAndPricedRoute() throws {
        // Билеты ещё не отмечены купленными — отклонение не считается.
        var unpurchased = makeTrip(route: makeDirectRoute(), ticketPurchased: false, phase: .routeSelected, budget: 300)
        unpurchased.expenses = [Expense(title: "Билеты", amount: 20, category: .tickets, source: .ticket)]
        XCTAssertNil(SummaryTextBuilder.stats(for: unpurchased).ticketPriceDelta)
        XCTAssertFalse(SummaryTextBuilder.text(for: unpurchased, stations: stations, now: now).contains("Отклонение"))

        // В маршруте нет цены — сравнивать не с чем.
        var unpricedRoute = makeDirectRoute()
        unpricedRoute.inbound[0].fares = []
        var unpricedTrip = makeTrip(route: unpricedRoute, ticketPurchased: true, phase: .preparation, budget: 300)
        unpricedTrip.expenses = [Expense(title: "Билеты", amount: 17.52, category: .tickets, source: .ticket)]
        XCTAssertNil(SummaryTextBuilder.stats(for: unpricedTrip).ticketPriceDelta)
        let unpricedText = SummaryTextBuilder.text(for: unpricedTrip, stations: stations, now: now)
        XCTAssertFalse(unpricedText.contains("Отклонение от цены расписания"))
        XCTAssertFalse(unpricedText.contains("Стоимость билетов по расписанию"))
        XCTAssertTrue(unpricedText.contains("Маршрут: №642 Светлогорск 06:45 → Гомель 07:50; №603 Гомель 18:40 → Светлогорск 22:00"))

        // Купленные билеты по цене расписания дают нулевое отклонение — строка не выводится.
        var exact = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation, budget: 300)
        exact.expenses = [Expense(title: "Билеты", amount: 17.52, category: .tickets, source: .ticket)]
        let exactDelta = try XCTUnwrap(SummaryTextBuilder.stats(for: exact).ticketPriceDelta)
        XCTAssertEqual(exactDelta, 0, accuracy: 1e-9)
        XCTAssertFalse(SummaryTextBuilder.text(for: exact, stations: stations, now: now).contains("Отклонение"))
    }

    // MARK: - Частные случаи

    func testSingleDiaryEntryPhotoCount() {
        var trip = makeEmptyTrip()
        trip.diary = [DiaryEntry(title: "Запись", text: "Текст", photoFileNames: ["one.jpg", "two.jpg"])]

        let text = SummaryTextBuilder.text(for: trip, stations: stations, now: now)
        XCTAssertTrue(text.components(separatedBy: "\n").contains("Дневник: 1 записей, 2 фото"))
    }

    func testWalkPlanWithNoVisitedStopsAndSingleRouteChange() {
        var trip = makeEmptyTrip()
        let place = makePlace(id: "p1", name: "Парк", category: .park, latitude: 52.43, longitude: 30.99)
        trip.walkPlan = [WalkPlanStop(place: place)]
        trip.routeChangesCount = 1

        let lines = SummaryTextBuilder.text(for: trip, stations: stations, now: now).components(separatedBy: "\n")
        XCTAssertTrue(lines.contains("Прогулка: 1 мест, посещено 0"))
        XCTAssertTrue(lines.contains("Маршрут менялся: 1 раз"))
    }

    func testMissingStationsFallBackToIdentifiersInsteadOfInventedNames() {
        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .preparation, budget: 300)
        let text = SummaryTextBuilder.text(for: trip, stations: [], now: now)
        let lines = text.components(separatedBy: "\n")

        XCTAssertTrue(lines.contains("Маршрут: №642 svetlogorsk 06:45 → zhlobin 07:30; №604 zhlobin 08:10 → gomel 11:10; №603 gomel 18:40 → zhlobin 21:55; №641 zhlobin 22:25 → svetlogorsk 23:15"))
        XCTAssertTrue(lines.contains("Стоимость билетов по расписанию: 23,70 BYN"))
    }

    func testCompletedChecklistOmitsRemainingLine() {
        var trip = makeEmptyTrip()
        trip.checklist = [
            ChecklistItem(title: "Паспорт", isDone: true, sortOrder: 0),
            ChecklistItem(title: "Билеты", isDone: true, sortOrder: 1)
        ]

        let lines = SummaryTextBuilder.text(for: trip, stations: stations, now: now).components(separatedBy: "\n")
        XCTAssertTrue(lines.contains("Сборы: 2 из 2 пунктов готовы"))
        XCTAssertFalse(lines.contains { $0.hasPrefix("Осталось:") }, "Когда всё собрано, строка остатка не выводится")
    }
}

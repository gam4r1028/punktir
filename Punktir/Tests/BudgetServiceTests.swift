import XCTest
@testable import Punktir

final class BudgetServiceTests: XCTestCase {
    private let linkedExpenseID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!

    /// Поездка с бюджетом 300 BYN:
    /// расходы — билет 17.52 (source .ticket), ручной «билет» 10.00 (category .tickets),
    /// обед 12.30 (food), подарок 20.00 (source .gift, связан с подарком);
    /// подарки — запланированный 50, «нужно купить» 30, связанный с расходом 40, купленный 60,
    /// отложенный 25 и запланированный, но уже связанный с другим расходом, 15.
    private func makeTripWithFinances() -> Trip {
        var trip = makeTrip(budget: 300)
        trip.expenses = [
            Expense(title: "Билеты туда и обратно", amount: 17.52, category: .tickets, date: TestTime.minsk("2026-12-21", 10, 0), source: .ticket),
            Expense(title: "Сувенирный билет", amount: 10.00, category: .tickets, date: TestTime.minsk("2026-12-22", 10, 0), source: .manual),
            Expense(title: "Обед", amount: 12.30, category: .food, date: TestTime.minsk("2026-12-29", 12, 0), source: .manual),
            Expense(title: "Подарок маме", amount: 20.00, category: .gifts, date: TestTime.minsk("2026-12-23", 10, 0), source: .gift, linkedGiftID: linkedExpenseID)
        ]
        trip.gifts = [
            Gift(recipient: "Мама", title: "Шарф", estimatedCost: 50, status: .planned),
            Gift(recipient: "Папа", title: "Кружка", estimatedCost: 30, status: .needToBuy),
            Gift(recipient: "Сестра", title: "Наушники", estimatedCost: 40, status: .planned, linkedExpenseID: linkedExpenseID),
            Gift(recipient: "Бабушка", title: "Сладости", estimatedCost: 60, status: .bought),
            Gift(recipient: "Друг", title: "Книга", estimatedCost: 25, status: .postponed),
            Gift(recipient: "Коллега", title: "Ежедневник", estimatedCost: 15, status: .planned, linkedExpenseID: UUID())
        ]
        return trip
    }

    // MARK: - Сводка

    func testEmptyTripSummary() {
        let summary = BudgetService.summary(for: makeTrip(budget: 300))
        XCTAssertEqual(summary.total, 300)
        XCTAssertEqual(summary.tickets, 0)
        XCTAssertEqual(summary.spent, 0)
        XCTAssertEqual(summary.planned, 0)
        XCTAssertEqual(summary.remaining, 300)
        XCTAssertEqual(summary.available, 300)
        XCTAssertFalse(summary.isOverBudget)
        XCTAssertEqual(summary.spentShare, 0)
        XCTAssertEqual(summary.plannedShare, 0)
    }

    func testSummarySeparatesTicketsSpentAndPlannedGifts() {
        let trip = makeTripWithFinances()
        let summary = BudgetService.summary(for: trip)

        XCTAssertEqual(summary.total, 300, accuracy: 0.0001)
        XCTAssertEqual(summary.tickets, 27.52, accuracy: 0.0001, "Билеты: источник .ticket и категория «Билеты»")
        XCTAssertEqual(summary.spent, 59.82, accuracy: 0.0001)
        XCTAssertEqual(summary.planned, 80, accuracy: 0.0001, "Только подарки planned/needToBuy без связанного расхода")
        XCTAssertEqual(summary.remaining, 240.18, accuracy: 0.0001)
        XCTAssertEqual(summary.available, 160.18, accuracy: 0.0001)
        XCTAssertFalse(summary.isOverBudget)
        XCTAssertEqual(summary.spentShare, 59.82 / 300, accuracy: 0.0001)
        XCTAssertEqual(summary.plannedShare, 80.0 / 300, accuracy: 0.0001)
    }

    func testTicketSourceCountsEvenWhenCategoryIsNotTickets() {
        var trip = makeTrip(budget: 100)
        trip.expenses = [
            Expense(title: "Сервисный сбор", amount: 5, category: .other, source: .ticket),
            Expense(title: "Ручной билет", amount: 7, category: .tickets, source: .manual),
            Expense(title: "Кофе", amount: 3, category: .drinks, source: .manual)
        ]
        let summary = BudgetService.summary(for: trip)
        XCTAssertEqual(summary.tickets, 12, accuracy: 0.0001)
        XCTAssertEqual(summary.spent, 15, accuracy: 0.0001)
        XCTAssertEqual(summary.remaining, 85, accuracy: 0.0001)
        XCTAssertEqual(summary.available, 85, accuracy: 0.0001)
        XCTAssertEqual(summary.planned, 0)
    }

    func testPlannedGiftIsIgnoredWhenItIsAlreadyLinkedToExpense() {
        var trip = makeTrip(budget: 200)
        trip.gifts = [
            Gift(recipient: "Мама", title: "Шарф", estimatedCost: 50, status: .needToBuy),
            Gift(recipient: "Мама", title: "Шарф (куплен)", estimatedCost: 50, status: .planned, linkedExpenseID: linkedExpenseID)
        ]
        let summary = BudgetService.summary(for: trip)
        XCTAssertEqual(summary.planned, 50, accuracy: 0.0001)
        XCTAssertEqual(summary.available, 150, accuracy: 0.0001)
    }

    // MARK: - Перерасход и доли

    func testOverBudgetIsReportedAndSharesAreClamped() {
        var trip = makeTrip(budget: 100)
        trip.expenses = [Expense(title: "Расходы", amount: 130, category: .other)]
        trip.gifts = [Gift(recipient: "Друг", title: "Книга", estimatedCost: 50, status: .planned)]

        let summary = BudgetService.summary(for: trip)
        XCTAssertEqual(summary.total, 100, accuracy: 0.0001)
        XCTAssertEqual(summary.spent, 130, accuracy: 0.0001)
        XCTAssertEqual(summary.planned, 50, accuracy: 0.0001)
        XCTAssertEqual(summary.remaining, -30, accuracy: 0.0001)
        XCTAssertEqual(summary.available, -80, accuracy: 0.0001)
        XCTAssertTrue(summary.isOverBudget)
        XCTAssertEqual(summary.spentShare, 1, accuracy: 0.0001)
        XCTAssertEqual(summary.plannedShare, 0, accuracy: 0.0001, "Доля планов не выходит за пределы остатка бюджета")
    }

    func testPlannedShareIsLimitedByUnspentBudget() {
        var trip = makeTrip(budget: 300)
        trip.expenses = [Expense(title: "Еда", amount: 50, category: .food)]
        trip.gifts = [Gift(recipient: "Друг", title: "Книга", estimatedCost: 400, status: .planned)]

        let summary = BudgetService.summary(for: trip)
        XCTAssertEqual(summary.spentShare, 50.0 / 300, accuracy: 0.0001)
        XCTAssertEqual(summary.plannedShare, 250.0 / 300, accuracy: 0.0001)
        XCTAssertEqual(summary.available, -150, accuracy: 0.0001)
        XCTAssertTrue(summary.isOverBudget)
    }

    func testZeroBudgetProducesZeroShares() {
        var trip = makeTrip(budget: 0)
        trip.expenses = [Expense(title: "Еда", amount: 10, category: .food)]
        trip.gifts = [Gift(recipient: "Друг", title: "Книга", estimatedCost: 15, status: .planned)]

        let summary = BudgetService.summary(for: trip)
        XCTAssertEqual(summary.total, 0)
        XCTAssertEqual(summary.spent, 10, accuracy: 0.0001)
        XCTAssertEqual(summary.planned, 15, accuracy: 0.0001)
        XCTAssertEqual(summary.remaining, -10, accuracy: 0.0001)
        XCTAssertEqual(summary.available, -25, accuracy: 0.0001)
        XCTAssertTrue(summary.isOverBudget)
        XCTAssertEqual(summary.spentShare, 0)
        XCTAssertEqual(summary.plannedShare, 0)
    }

    // MARK: - Категории

    func testExpensesInCategoryAreFilteredAndSortedNewestFirst() {
        var trip = makeTripWithFinances()
        trip.expenses.append(Expense(title: "Кофе", amount: 2.50, category: .food, date: TestTime.minsk("2026-12-29", 15, 0)))
        trip.expenses.append(Expense(title: "Чай", amount: 4.00, category: .drinks, date: TestTime.minsk("2026-12-29", 13, 0)))

        let food = BudgetService.expenses(in: trip, category: .food)
        XCTAssertEqual(food.map(\.title), ["Кофе", "Обед"])
        XCTAssertEqual(food.map(\.amount), [2.50, 12.30])

        let tickets = BudgetService.expenses(in: trip, category: .tickets)
        XCTAssertEqual(tickets.map(\.title), ["Сувенирный билет", "Билеты туда и обратно"])

        let gifts = BudgetService.expenses(in: trip, category: .gifts)
        XCTAssertEqual(gifts.map(\.title), ["Подарок маме"])

        XCTAssertTrue(BudgetService.expenses(in: trip, category: .entertainment).isEmpty)
    }

    func testTotalsByCategoryFollowEnumOrderAndOmitEmptyCategories() {
        var trip = makeTripWithFinances()
        trip.expenses.append(Expense(title: "Кофе", amount: 2.50, category: .food, date: TestTime.minsk("2026-12-29", 15, 0)))
        trip.expenses.append(Expense(title: "Чай", amount: 3.00, category: .drinks, date: TestTime.minsk("2026-12-29", 13, 0)))
        trip.expenses.append(Expense(title: "Прочее", amount: 5.00, category: .other, date: TestTime.minsk("2026-12-28", 10, 0)))

        let totals = BudgetService.totalsByCategory(trip)
        XCTAssertEqual(totals.map { $0.category }, [.tickets, .gifts, .food, .drinks, .other])
        let amounts = totals.map { $0.amount }
        XCTAssertEqual(amounts.count, 5)
        XCTAssertEqual(amounts[0], 27.52, accuracy: 0.0001)
        XCTAssertEqual(amounts[1], 20.00, accuracy: 0.0001)
        XCTAssertEqual(amounts[2], 14.80, accuracy: 0.0001)
        XCTAssertEqual(amounts[3], 3.00, accuracy: 0.0001)
        XCTAssertEqual(amounts[4], 5.00, accuracy: 0.0001)

        XCTAssertTrue(BudgetService.totalsByCategory(makeTrip(budget: 300)).isEmpty)
    }
}

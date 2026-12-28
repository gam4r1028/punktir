import Foundation

struct BudgetSummary: Equatable {
    var total: Double
    var tickets: Double
    var spent: Double
    var planned: Double
    var remaining: Double
    var available: Double

    var isOverBudget: Bool { available < 0 }
    var spentShare: Double { total > 0 ? min(1, max(0, spent / total)) : 0 }
    var plannedShare: Double { total > 0 ? min(1 - spentShare, max(0, planned / total)) : 0 }
}

enum BudgetService {
    /// - tickets: фактические расходы на билеты (включая ручную корректировку);
    /// - spent: все фактические расходы;
    /// - planned: стоимость ещё не купленных подарков;
    /// - remaining: бюджет минус фактические расходы;
    /// - available: бюджет минус фактические расходы и запланированные траты.
    static func summary(for trip: Trip) -> BudgetSummary {
        let tickets = trip.expenses
            .filter { $0.source == .ticket || $0.category == .tickets }
            .reduce(0) { $0 + $1.amount }
        let spent = trip.expenses.reduce(0) { $0 + $1.amount }
        let planned = trip.gifts
            .filter { $0.status.isPlannedSpend && $0.linkedExpenseID == nil }
            .reduce(0) { $0 + $1.estimatedCost }
        return BudgetSummary(
            total: trip.budgetTotal,
            tickets: tickets,
            spent: spent,
            planned: planned,
            remaining: trip.budgetTotal - spent,
            available: trip.budgetTotal - spent - planned
        )
    }

    static func expenses(in trip: Trip, category: ExpenseCategory) -> [Expense] {
        trip.expenses.filter { $0.category == category }.sorted { $0.date > $1.date }
    }

    static func totalsByCategory(_ trip: Trip) -> [(category: ExpenseCategory, amount: Double)] {
        ExpenseCategory.allCases.compactMap { category in
            let total = expenses(in: trip, category: category).reduce(0) { $0 + $1.amount }
            return total > 0 ? (category, total) : nil
        }
    }
}

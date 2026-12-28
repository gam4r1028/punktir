import SwiftUI

struct ExpenseEditorTarget: Identifiable {
    let id = UUID()
    let tripID: UUID
    let expense: Expense?
}

struct BudgetEditorTarget: Identifiable {
    let id = UUID()
    let tripID: UUID
    let currentBudget: Double
}

/// Бюджет поездки: сводка, расходы по категориям и список всех расходов.
/// Ручные расходы можно менять и удалять; связанные с билетами и подарками
/// строки заблокированы и управляются только через свои разделы.
struct BudgetSectionView: View {
    let tripID: UUID

    @EnvironmentObject private var appState: AppState

    @State private var budgetTarget: BudgetEditorTarget?
    @State private var expenseTarget: ExpenseEditorTarget?
    @State private var pendingDelete: Expense?

    private var trip: Trip? { appState.trip(id: tripID) }

    var body: some View {
        if let trip {
            let summary = BudgetService.summary(for: trip)
            let sortedExpenses = trip.expenses.sorted { $0.date > $1.date }
            VStack(alignment: .leading, spacing: 16) {
                summaryCard(trip: trip, summary: summary)
                if !BudgetService.totalsByCategory(trip).isEmpty {
                    categoryCard(trip: trip)
                }
                expensesCard(trip: trip, expenses: sortedExpenses)
            }
            .sheet(item: $budgetTarget) { target in
                BudgetEditSheet(tripID: target.tripID, initialBudget: target.currentBudget)
                    .environmentObject(appState)
            }
            .sheet(item: $expenseTarget) { target in
                ExpenseEditorSheet(tripID: target.tripID, expense: target.expense)
                    .environmentObject(appState)
            }
            .alert(item: $pendingDelete) { expense in
                Alert(
                    title: Text("Удалить расход?"),
                    message: Text("«\(expense.title)» на \(Money.format(expense.amount)) будет удалён. Сразу после удаления его можно вернуть кнопкой «Вернуть» в уведомлении."),
                    primaryButton: .destructive(Text("Удалить")) {
                        appState.deleteExpense(tripID: tripID, expenseID: expense.id)
                        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .warning)
                    },
                    secondaryButton: .cancel(Text("Отмена"))
                )
            }
        } else {
            NoticeBanner(
                text: "Поездка не найдена. Вернитесь к списку поездок на вкладке «Маршрут».",
                icon: "exclamationmark.triangle.fill",
                tint: Theme.warning
            )
        }
    }

    // MARK: - Summary

    private func summaryCard(trip: Trip, summary: BudgetSummary) -> some View {
        CardShell(padding: 18, tint: (summary.isOverBudget ? Theme.danger : Theme.positive).opacity(0.35)) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Бюджет поездки",
                    subtitle: "Общий бюджет можно менять на любом этапе — маршрут и напоминания не изменятся",
                    icon: "banknote.fill"
                )

                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(summary.isOverBudget ? "ПЕРЕРАСХОД С УЧЁТОМ ПЛАНОВ" : "СВОБОДНО С УЧЁТОМ ПЛАНОВ")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(0.8)
                            .foregroundStyle(Theme.textTertiary)
                        Text(Money.format(summary.isOverBudget ? -summary.available : summary.available))
                            .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                            .foregroundStyle(summary.isOverBudget ? Theme.danger : Theme.positive)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .accessibilityIdentifier("budget.available")
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Бюджет")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Text(Money.format(summary.total))
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .monospacedDigit()
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    BudgetProgressBar(
                        spentShare: summary.spentShare,
                        plannedShare: summary.plannedShare,
                        isOverBudget: summary.isOverBudget
                    )
                    HStack(spacing: 10) {
                        legendDot(title: "Потрачено", value: Money.format(summary.spent), color: Theme.accent)
                        if summary.planned > 0 {
                            legendDot(title: "Подарки в плане", value: Money.format(summary.planned), color: Theme.violet)
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                    StatTile(title: "Потрачено", value: Money.format(summary.spent), icon: "cart.fill", tint: Theme.accent)
                    StatTile(title: "Осталось", value: Money.format(summary.remaining), icon: "wallet.pass.fill", tint: summary.remaining < 0 ? Theme.danger : Theme.positive)
                    StatTile(title: "Билеты", value: Money.format(summary.tickets), icon: "ticket.fill", tint: Theme.violet)
                    StatTile(title: "Подарки в плане", value: Money.format(summary.planned), icon: "gift.fill", tint: Theme.warning)
                }

                if summary.isOverBudget {
                    NoticeBanner(
                        text: "Расходы и запланированные подарки превышают бюджет на \(Money.format(-summary.available)). Можно увеличить бюджет или пересмотреть планы.",
                        icon: "exclamationmark.triangle.fill",
                        tint: Theme.danger
                    )
                }

                HStack(spacing: 10) {
                    Button {
                        budgetTarget = BudgetEditorTarget(tripID: tripID, currentBudget: trip.budgetTotal)
                    } label: {
                        Label("Изменить бюджет", systemImage: "slider.horizontal.3")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("budget.edit")

                    Button {
                        expenseTarget = ExpenseEditorTarget(tripID: tripID, expense: nil)
                    } label: {
                        Label("Добавить расход", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("companion.expense.add")
                }

                Text("Свободно = бюджет − все фактические расходы − запланированные подарки, по которым ещё нет расхода. Осталось = бюджет − фактические расходы.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func legendDot(title: String, value: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text("\(title): \(value)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    // MARK: - Categories

    private func categoryCard(trip: Trip) -> some View {
        let totals = BudgetService.totalsByCategory(trip)
        let maxAmount = totals.map(\.amount).max() ?? 0
        return CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Расходы по категориям", subtitle: "Фактические траты без запланированных подарков", icon: "chart.bar.fill")
                ForEach(Array(totals.indices), id: \.self) { index in
                    let item = totals[index]
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Image(systemName: item.category.icon)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(item.category.tint)
                                .frame(width: 20)
                            Text(item.category.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer(minLength: 4)
                            Text(Money.format(item.amount))
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                                .monospacedDigit()
                        }
                        LinearProgressBar(
                            value: maxAmount > 0 ? item.amount / maxAmount : 0,
                            tint: item.category.tint,
                            height: 6
                        )
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: - Expenses

    private func expensesCard(trip: Trip, expenses: [Expense]) -> some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Расходы",
                    subtitle: expenses.isEmpty ? "Пока ничего не добавлено" : "Всего записей: \(expenses.count) · новые сверху",
                    icon: "list.bullet.rectangle.fill"
                )
                if expenses.isEmpty {
                    NoticeBanner(
                        text: "Добавьте первый расход: проезд, еду, напитки или подарки. Расходы на билеты и купленные подарки появляются автоматически при подтверждении.",
                        icon: "cart.badge.plus",
                        tint: Theme.textSecondary
                    )
                } else {
                    ForEach(Array(expenses.indices), id: \.self) { index in
                        expenseRow(expense: expenses[index], index: index)
                        if index < expenses.count - 1 {
                            HairlineDivider()
                        }
                    }
                }
            }
        }
    }

    private func expenseRow(expense: Expense, index: Int) -> some View {
        let editable = expense.source == .manual
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                IconBadge(systemName: expense.category.icon, tint: expense.category.tint, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(expense.title)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("companion.expense.title.\(index)")
                    FlowLayout(spacing: 6) {
                        TagPill(text: expense.category.title, tint: expense.category.tint)
                        TagPill(text: DateFormatters.dayShort.string(from: expense.date), icon: "calendar", tint: Theme.textSecondary)
                        TagPill(text: expense.source.title, icon: editable ? "pencil" : "lock.fill", tint: editable ? Theme.textSecondary : Theme.warning)
                    }
                    if !expense.note.isEmpty {
                        Text(expense.note)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                Text(Money.format(expense.amount))
                    .font(.system(.headline, design: .rounded, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            if editable {
                HStack(spacing: 8) {
                    ChipActionButton(title: "Изменить", icon: "pencil", tint: Theme.accent) {
                        expenseTarget = ExpenseEditorTarget(tripID: tripID, expense: expense)
                    }
                    .accessibilityIdentifier("companion.expense.edit.\(index)")
                    ChipActionButton(title: "Удалить", icon: "trash", tint: Theme.danger, role: .destructive) {
                        pendingDelete = expense
                    }
                    .accessibilityIdentifier("companion.expense.delete.\(index)")
                    Spacer(minLength: 0)
                }
            } else {
                Text(expense.source == .ticket
                     ? "Связан с покупкой билетов: изменить или удалить можно только через отмену покупки до отправления."
                     : "Связан с подарком: сумма и удаление меняются через статус подарка в разделе «Подарки».")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

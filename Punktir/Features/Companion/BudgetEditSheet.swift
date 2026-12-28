import SwiftUI

/// Изменение общего бюджета поездки. Доступно на любом этапе и не затрагивает
/// выбранный маршрут, расходы или напоминания — только пересчитывает остаток.
struct BudgetEditSheet: View {
    let tripID: UUID

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var amountText: String
    @State private var validationMessage: String?

    init(tripID: UUID, initialBudget: Double) {
        self.tripID = tripID
        _amountText = State(initialValue: String(format: "%.0f", initialBudget))
    }

    private var trip: Trip? { appState.trip(id: tripID) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let trip {
                        let summary = BudgetService.summary(for: trip)
                        CardShell(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader(title: "Текущий бюджет", icon: "banknote.fill")
                                HStack(alignment: .firstTextBaseline) {
                                    Text(Money.format(summary.total))
                                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                                        .foregroundStyle(Theme.textPrimary)
                                        .monospacedDigit()
                                    Spacer(minLength: 6)
                                    Text("Потрачено \(Money.format(summary.spent))")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(Theme.textSecondary)
                                        .monospacedDigit()
                                }
                                Text("Запланированные подарки без расхода: \(Money.format(summary.planned)). Свободно сейчас: \(Money.format(summary.available)).")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Новый бюджет", icon: "slider.horizontal.3")
                            AppNumberField(
                                title: "Общий бюджет поездки",
                                placeholder: "300",
                                text: $amountText,
                                icon: "banknote.fill",
                                suffix: "BYN"
                            )
                            .accessibilityIdentifier("budgetEditor.amount")

                            VStack(alignment: .leading, spacing: 8) {
                                Text("Быстрый выбор")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                FlowLayout(spacing: 8) {
                                    ForEach(BudgetPresets.values, id: \.self) { value in
                                        FilterChip(
                                            title: "\(Int(value))",
                                            isSelected: AppNumberField.parse(amountText) == value,
                                            tint: Theme.positive
                                        ) {
                                            amountText = String(format: "%.0f", value)
                                            validationMessage = nil
                                            Haptics.selection(enabled: appState.settings.hapticsEnabled)
                                        }
                                        .accessibilityIdentifier("budgetEditor.preset.\(Int(value))")
                                    }
                                }
                            }

                            if let validationMessage {
                                NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                            }

                            Button {
                                save()
                            } label: {
                                Label("Сохранить бюджет", systemImage: "checkmark.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .prominentAction()
                            .accessibilityIdentifier("budgetEditor.save")

                            Text("Бюджет можно поставить равным нулю — тогда приложение будет считать любой расход перерасходом. Отрицательные значения не принимаются.")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Бюджет поездки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("budgetEditor.cancel")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        guard let value = AppNumberField.parse(amountText), value >= 0 else {
            validationMessage = "Введите бюджет числом не меньше нуля, например 300."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        validationMessage = nil
        if appState.updateTripBudget(tripID: tripID, budget: value) {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
            dismiss()
        } else {
            validationMessage = "Не удалось найти поездку для изменения бюджета."
        }
    }
}

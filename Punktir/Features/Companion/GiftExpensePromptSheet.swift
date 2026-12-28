import SwiftUI

/// Предложение добавить купленный подарок в расходы. Показывается из корня
/// приложения, чтобы не конфликтовать с листами редактора подарка. Если лист
/// закрыли свайпом или кнопкой «Не добавлять», предложение снимается без
/// создания расхода.
struct GiftExpensePromptSheet: View {
    let prompt: GiftExpensePrompt

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var amountText: String
    @State private var validationMessage: String?

    init(prompt: GiftExpensePrompt) {
        self.prompt = prompt
        _amountText = State(initialValue: Self.formatAmount(prompt.suggestedAmount))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    CardShell(padding: 18, tint: Theme.violet.opacity(0.35)) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .top, spacing: 12) {
                                IconBadge(systemName: "gift.fill", tint: Theme.violet, size: 48)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Подарок куплен")
                                        .font(.system(.headline, design: .rounded, weight: .bold))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text("\(prompt.recipient) — \(prompt.giftTitle)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }

                            Text("Добавить фактическую сумму покупки в расходы поездки? Это уменьшит свободный остаток бюджета, но не изменит статус подарка.")
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)

                            AppNumberField(
                                title: "Фактическая сумма",
                                placeholder: "0,00",
                                text: $amountText,
                                icon: "banknote.fill",
                                suffix: "BYN"
                            )
                            .accessibilityIdentifier("giftPrompt.amount")

                            if let validationMessage {
                                NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                            }

                            Button {
                                confirm()
                            } label: {
                                Label("Добавить в расходы", systemImage: "plus.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .prominentAction()
                            .accessibilityIdentifier("giftPrompt.confirm")

                            Button {
                                decline()
                            } label: {
                                Label("Не добавлять", systemImage: "xmark.circle")
                                    .frame(maxWidth: .infinity)
                            }
                            .secondaryAction()
                            .accessibilityIdentifier("giftPrompt.decline")
                        }
                    }

                    Text("Если передумаете, подарок можно отредактировать и добавить сумму позже или изменить статус — связанный расход удалится. Сумма должна быть больше нуля.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 20)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Расход на подарок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Не сейчас") { decline() }
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("giftPrompt.skip")
                }
            }
        }
        .onDisappear {
            if appState.giftExpensePrompt?.id == prompt.id {
                appState.declineGiftExpense()
            }
        }
    }

    private func confirm() {
        guard let amount = AppNumberField.parse(amountText), amount > 0 else {
            validationMessage = "Введите фактическую сумму больше нуля, например 45,50. Если расход не нужен, нажмите «Не добавлять»."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        validationMessage = nil
        appState.confirmGiftExpense(giftID: prompt.giftID, amount: amount)
        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
        dismiss()
    }

    private func decline() {
        appState.declineGiftExpense()
        dismiss()
    }

    private static func formatAmount(_ value: Double) -> String {
        if value <= 0 { return "" }
        if value == value.rounded() { return String(format: "%.0f", value) }
        return String(format: "%.2f", value)
    }
}

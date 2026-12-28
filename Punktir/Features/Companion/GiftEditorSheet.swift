import SwiftUI

struct GiftEditorTarget: Identifiable {
    let id = UUID()
    let tripID: UUID
    let gift: Gift?
}

/// Форма подарка. После успешного сохранения, если AppState запросил
/// добавление покупки в расходы, форма забирает запрос себе, очищает его в
/// AppState и передаёт родителю через `onFinished`, чтобы тот показал
/// предложение после закрытия этого листа.
struct GiftEditorSheet: View {
    let tripID: UUID
    let gift: Gift?
    let onFinished: (GiftExpensePrompt?) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var recipient: String
    @State private var title: String
    @State private var costText: String
    @State private var shop: String
    @State private var note: String
    @State private var status: GiftStatus
    @State private var validationMessage: String?

    init(tripID: UUID, gift: Gift?, onFinished: @escaping (GiftExpensePrompt?) -> Void) {
        self.tripID = tripID
        self.gift = gift
        self.onFinished = onFinished
        _recipient = State(initialValue: gift?.recipient ?? "")
        _title = State(initialValue: gift?.title ?? "")
        _costText = State(initialValue: Self.formatCost(gift?.estimatedCost ?? 0))
        _shop = State(initialValue: gift?.shop ?? "")
        _note = State(initialValue: gift?.note ?? "")
        _status = State(initialValue: gift?.status ?? .planned)
    }

    private var isEditing: Bool { gift != nil }

    private var linkedExpense: Expense? {
        guard let linkedID = gift?.linkedExpenseID else { return nil }
        return appState.trip(id: tripID)?.expenses.first(where: { $0.id == linkedID })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(
                                title: isEditing ? "Изменение подарка" : "Новый подарок",
                                subtitle: "Получатель, что подарить и примерная стоимость",
                                icon: "gift.fill"
                            )
                            AppTextField(title: "Кому", placeholder: "Например, маме", text: $recipient, icon: "person.fill")
                                .accessibilityIdentifier("giftEditor.recipient")
                            AppTextField(title: "Что подарить", placeholder: "Например, тёплый шарф", text: $title, icon: "gift.fill")
                                .accessibilityIdentifier("giftEditor.title")
                            AppNumberField(title: "Примерная стоимость", placeholder: "0,00", text: $costText, icon: "banknote.fill", suffix: "BYN")
                                .accessibilityIdentifier("giftEditor.cost")
                            if let linkedExpense {
                                NoticeBanner(
                                    text: "В расходах уже учтено \(Money.format(linkedExpense.amount)). При смене статуса на «Куплено» можно будет обновить фактическую сумму.",
                                    icon: "checkmark.circle.fill",
                                    tint: Theme.positive
                                )
                            }
                        }
                    }

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Статус", icon: "flag.fill")
                            FlowLayout(spacing: 8) {
                                ForEach(GiftStatus.allCases) { item in
                                    FilterChip(title: item.title, icon: item.icon, isSelected: status == item, tint: tint(for: item)) {
                                        status = item
                                        Haptics.selection(enabled: appState.settings.hapticsEnabled)
                                    }
                                    .accessibilityIdentifier("giftEditor.status.\(item.rawValue)")
                                }
                            }
                            if status == .bought, linkedExpense == nil {
                                NoticeBanner(
                                    text: "После сохранения приложение предложит добавить фактическую сумму покупки в расходы поездки. Добавить её можно и позже.",
                                    icon: "banknote.fill",
                                    tint: Theme.violet
                                )
                            }
                            if status != .bought, linkedExpense != nil {
                                NoticeBanner(
                                    text: "Если сменить статус на «\(status.title)», связанный расход на подарок будет удалён из бюджета.",
                                    icon: "exclamationmark.triangle.fill",
                                    tint: Theme.warning
                                )
                            }
                        }
                    }

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Магазин и заметка", subtitle: "Необязательно", icon: "bag.fill")
                            AppTextField(title: "Где купить или куплено", placeholder: "Например, универмаг или рынок", text: $shop, icon: "bag.fill")
                                .accessibilityIdentifier("giftEditor.shop")
                            AppTextField(title: "Заметка", placeholder: "Размер, цвет, пожелания", text: $note, icon: "note.text")
                                .accessibilityIdentifier("giftEditor.note")
                        }
                    }

                    if let validationMessage {
                        NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                    }

                    Button {
                        save()
                    } label: {
                        Label(isEditing ? "Сохранить изменения" : "Добавить подарок", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("giftEditor.save")
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle(isEditing ? "Подарок" : "Новый подарок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("giftEditor.cancel")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func tint(for status: GiftStatus) -> Color {
        switch status {
        case .planned: return Theme.accent
        case .needToBuy: return Theme.warning
        case .bought: return Theme.positive
        case .postponed: return Theme.textSecondary
        }
    }

    private func save() {
        let trimmedRecipient = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRecipient.isEmpty else {
            validationMessage = "Укажите, кому предназначен подарок."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        guard !trimmedTitle.isEmpty else {
            validationMessage = "Укажите, что подарить."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        let trimmedCost = costText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cost: Double
        if trimmedCost.isEmpty {
            cost = 0
        } else if let parsed = AppNumberField.parse(trimmedCost), parsed >= 0 {
            cost = parsed
        } else {
            validationMessage = "Стоимость должна быть числом не меньше нуля. Оставьте поле пустым, если цена пока неизвестна."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        validationMessage = nil

        let ok: Bool
        if let gift {
            ok = appState.updateGift(
                tripID: tripID,
                giftID: gift.id,
                recipient: trimmedRecipient,
                title: trimmedTitle,
                estimatedCost: cost,
                shop: shop,
                note: note,
                status: status
            )
        } else {
            ok = appState.addGift(
                tripID: tripID,
                recipient: trimmedRecipient,
                title: trimmedTitle,
                estimatedCost: cost,
                shop: shop,
                note: note,
                status: status
            )
        }
        guard ok else {
            validationMessage = "Не удалось сохранить подарок. Проверьте данные и попробуйте ещё раз."
            return
        }

        let pendingPrompt = appState.giftExpensePrompt
        if pendingPrompt != nil {
            appState.giftExpensePrompt = nil
        }
        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
        onFinished(pendingPrompt)
        dismiss()
    }

    private static func formatCost(_ value: Double) -> String {
        guard value > 0 else { return "" }
        if value == value.rounded() { return String(format: "%.0f", value) }
        return String(format: "%.2f", value)
    }
}

import SwiftUI

/// Добавление или редактирование ручного расхода. Связанные расходы (билеты,
/// подарки) сюда не открываются: их источниками управляют отдельные разделы.
struct ExpenseEditorSheet: View {
    let tripID: UUID
    let expense: Expense?

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var amountText: String
    @State private var category: ExpenseCategory
    @State private var date: Date
    @State private var note: String
    @State private var validationMessage: String?

    init(tripID: UUID, expense: Expense?) {
        self.tripID = tripID
        self.expense = expense
        _title = State(initialValue: expense?.title ?? "")
        _amountText = State(initialValue: expense.map { String(format: "%.2f", $0.amount).replacingOccurrences(of: ".00", with: "") } ?? "")
        _category = State(initialValue: expense?.category ?? .food)
        _date = State(initialValue: expense?.date ?? Date())
        _note = State(initialValue: expense?.note ?? "")
    }

    private var isEditing: Bool { expense != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(
                                title: isEditing ? "Изменение расхода" : "Новый расход",
                                subtitle: "Расход сохраняется только в этой поездке и не отправляется в сеть",
                                icon: "cart.fill"
                            )
                            AppTextField(
                                title: "Название",
                                placeholder: "Например, обед в кафе",
                                text: $title,
                                icon: "textformat"
                            )
                            .accessibilityIdentifier("expenseEditor.title")
                            AppNumberField(
                                title: "Сумма",
                                placeholder: "0,00",
                                text: $amountText,
                                icon: "banknote.fill",
                                suffix: "BYN"
                            )
                            .accessibilityIdentifier("expenseEditor.amount")
                        }
                    }

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Категория", icon: "square.grid.2x2.fill")
                            FlowLayout(spacing: 8) {
                                ForEach(ExpenseCategory.allCases) { item in
                                    FilterChip(
                                        title: item.title,
                                        icon: item.icon,
                                        isSelected: category == item,
                                        tint: item.tint
                                    ) {
                                        category = item
                                        Haptics.selection(enabled: appState.settings.hapticsEnabled)
                                    }
                                    .accessibilityIdentifier("expenseEditor.category.\(item.rawValue)")
                                }
                            }
                            if category == .gifts {
                                NoticeBanner(
                                    text: "Ручной расход в категории «Подарки» не связан со списком подарков. Чтобы подарок учитывался в планах, добавьте его в разделе «Подарки».",
                                    icon: "info.circle.fill",
                                    tint: Theme.textSecondary
                                )
                            }
                            if category == .tickets {
                                NoticeBanner(
                                    text: "Ручной расход в категории «Билеты» не меняет стоимость выбранного маршрута и не заменяет подтверждение покупки билетов.",
                                    icon: "info.circle.fill",
                                    tint: Theme.textSecondary
                                )
                            }
                        }
                    }

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Дата и заметка", icon: "calendar")
                            DatePicker("Дата расхода", selection: $date, displayedComponents: .date)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .tint(Theme.accent)
                                .accessibilityIdentifier("expenseEditor.date")
                            AppTextField(
                                title: "Заметка",
                                placeholder: "Необязательно: где куплено, подробности",
                                text: $note,
                                icon: "note.text"
                            )
                            .accessibilityIdentifier("expenseEditor.note")
                        }
                    }

                    if let validationMessage {
                        NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                    }

                    Button {
                        save()
                    } label: {
                        Label(isEditing ? "Сохранить изменения" : "Добавить расход", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("expenseEditor.save")
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle(isEditing ? "Расход" : "Новый расход")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("expenseEditor.cancel")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            validationMessage = "Укажите название расхода, например «Обед»."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        guard let amount = AppNumberField.parse(amountText), amount > 0 else {
            validationMessage = "Введите сумму больше нуля, например 12,50."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        validationMessage = nil
        let ok: Bool
        if let expense {
            ok = appState.updateExpense(
                tripID: tripID,
                expenseID: expense.id,
                title: trimmedTitle,
                amount: amount,
                category: category,
                date: date,
                note: note
            )
        } else {
            ok = appState.addExpense(
                tripID: tripID,
                title: trimmedTitle,
                amount: amount,
                category: category,
                date: date,
                note: note
            )
        }
        if ok {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
            dismiss()
        } else {
            validationMessage = "Не удалось сохранить расход. Проверьте данные и попробуйте ещё раз."
        }
    }
}

import SwiftUI

/// Список сборов: чек-лист вещей с отметками, переименованием, порядком,
/// удалением и сбросом к стандартному набору. Переименование и сброс идут
/// через одно `.alert`-представление, управляемое enum-состоянием.
struct ChecklistSectionView: View {
    let tripID: UUID

    @EnvironmentObject private var appState: AppState

    @State private var newItemTitle = ""
    @State private var validationMessage: String?
    @State private var renameText = ""
    @State private var activeAlert: ChecklistAlert?

    private enum ChecklistAlert: Identifiable {
        case rename(id: UUID, title: String)
        case reset

        var id: String {
            switch self {
            case .rename(let id, _): return "rename-\(id.uuidString)"
            case .reset: return "reset"
            }
        }
    }

    private var trip: Trip? { appState.trip(id: tripID) }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { activeAlert != nil },
            set: { isPresented in
                if !isPresented { activeAlert = nil }
            }
        )
    }

    private var alertTitle: String {
        guard let activeAlert else { return "" }
        switch activeAlert {
        case .rename: return "Переименовать пункт"
        case .reset: return "Сбросить список сборов?"
        }
    }

    var body: some View {
        if let trip {
            let items = trip.sortedChecklist
            let done = items.filter(\.isDone).count
            VStack(alignment: .leading, spacing: 16) {
                progressCard(items: items, done: done)
                addCard
                listCard(items: items)
            }
            .alert(alertTitle, isPresented: alertBinding) {
                if let alert = activeAlert {
                    switch alert {
                    case .rename(let id, _):
                        TextField("Название пункта", text: $renameText)
                        Button("Сохранить") {
                            let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                appState.updateChecklistItemTitle(tripID: tripID, itemID: id, title: trimmed)
                                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
                            }
                            activeAlert = nil
                        }
                        Button("Отмена", role: .cancel) {
                            activeAlert = nil
                        }
                    case .reset:
                        Button("Сбросить", role: .destructive) {
                            appState.resetChecklist(tripID: tripID)
                            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .warning)
                            activeAlert = nil
                        }
                        Button("Отмена", role: .cancel) {
                            activeAlert = nil
                        }
                    }
                } else {
                    Button("Закрыть", role: .cancel) {
                        activeAlert = nil
                    }
                }
            } message: {
                if let alert = activeAlert {
                    switch alert {
                    case .rename:
                        Text("Введите новое название пункта списка сборов.")
                    case .reset:
                        Text("Ваши пункты и отметки будут заменены стандартным списком из \(ChecklistItem.defaultTitles.count) вещей. Это действие нельзя отменить.")
                    }
                } else {
                    Text("")
                }
            }
        } else {
            NoticeBanner(
                text: "Поездка не найдена. Вернитесь к списку поездок на вкладке «Маршрут».",
                icon: "exclamationmark.triangle.fill",
                tint: Theme.warning
            )
        }
    }

    // MARK: - Progress

    private func progressCard(items: [ChecklistItem], done: Int) -> some View {
        let progress = items.isEmpty ? 0 : Double(done) / Double(items.count)
        return CardShell(padding: 18, tint: Theme.accent.opacity(0.3)) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Сборы",
                    subtitle: "Отмечайте, что уже собрано. Список хранится в поездке и не синхронизируется с другими устройствами.",
                    icon: "checklist"
                )
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("СОБРАНО")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(0.8)
                            .foregroundStyle(Theme.textTertiary)
                        Text("\(done) из \(items.count)")
                            .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                            .foregroundStyle(progress >= 1 && !items.isEmpty ? Theme.positive : Theme.accent)
                            .monospacedDigit()
                            .accessibilityIdentifier("checklist.progress")
                    }
                    Spacer(minLength: 6)
                    Text(progress >= 1 && !items.isEmpty ? "Всё собрано!" : "Осталось \(max(0, items.count - done))")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(progress >= 1 && !items.isEmpty ? Theme.positive : Theme.textSecondary)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LinearProgressBar(value: progress, tint: progress >= 1 && !items.isEmpty ? Theme.positive : Theme.accent, height: 9)
                Button(role: .destructive) {
                    activeAlert = .reset
                } label: {
                    Label("Сбросить к стандартному списку", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("checklist.reset")
            }
        }
    }

    // MARK: - Add

    private var addCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Добавить пункт", icon: "plus.circle.fill")
                HStack(alignment: .bottom, spacing: 10) {
                    AppTextField(
                        title: "Что взять с собой",
                        placeholder: "Например, термос или зонт",
                        text: $newItemTitle,
                        icon: "textformat"
                    )
                    .onSubmit { addItem() }
                    .accessibilityIdentifier("checklist.newItem")

                    Button {
                        addItem()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(canAdd ? Color.white : Theme.textTertiary)
                            .frame(width: 48, height: 48)
                            .background(canAdd ? Theme.accent : Theme.surfaceMuted, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canAdd)
                    .accessibilityLabel("Добавить пункт в список сборов")
                    .accessibilityIdentifier("checklist.add")
                }
                if let validationMessage {
                    NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                }
                Text("Новые пункты добавляются в конец списка. Название можно изменить кнопкой с карандашом, а порядок — стрелками.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var canAdd: Bool {
        !newItemTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func addItem() {
        let trimmed = newItemTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            validationMessage = "Введите название пункта, например «Паспорт» или «Зонт»."
            return
        }
        validationMessage = nil
        appState.addChecklistItem(tripID: tripID, title: trimmed)
        newItemTitle = ""
        Haptics.impact(enabled: appState.settings.hapticsEnabled, style: .light)
    }

    // MARK: - List

    private func listCard(items: [ChecklistItem]) -> some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(
                    title: "Вещи в дорогу",
                    subtitle: items.isEmpty ? "Список пуст — добавьте первый пункт выше" : "Пунктов: \(items.count)",
                    icon: "bag.fill"
                )
                if items.isEmpty {
                    NoticeBanner(
                        text: "В списке нет ни одного пункта. Добавьте то, что нельзя забыть, или сбросьте список к стандартному набору.",
                        icon: "bag",
                        tint: Theme.textSecondary
                    )
                } else {
                    ForEach(Array(items.indices), id: \.self) { index in
                        let item = items[index]
                        itemRow(item: item, index: index, items: items)
                        if index < items.count - 1 {
                            HairlineDivider()
                        }
                    }
                }
            }
        }
    }

    private func itemRow(item: ChecklistItem, index: Int, items: [ChecklistItem]) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                appState.toggleChecklistItem(tripID: tripID, itemID: item.id)
                Haptics.selection(enabled: appState.settings.hapticsEnabled)
            } label: {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.isDone ? Theme.positive : Theme.textTertiary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isDone ? "Снять отметку с пункта \(item.title)" : "Отметить пункт \(item.title) собранным")
            .accessibilityIdentifier("checklist.item.\(index).toggle")

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(item.isDone ? Theme.textSecondary : Theme.textPrimary)
                    .strikethrough(item.isDone, color: Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("checklist.item.\(index).title")
                if item.isDefault {
                    Text("Из стандартного списка")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            Spacer(minLength: 0)

            iconButton("arrow.up", label: "Поднять пункт выше", identifier: "checklist.item.\(index).up", disabled: index == 0) {
                appState.moveChecklistItems(tripID: tripID, from: IndexSet(integer: index), to: index - 1)
                Haptics.selection(enabled: appState.settings.hapticsEnabled)
            }
            iconButton("arrow.down", label: "Опустить пункт ниже", identifier: "checklist.item.\(index).down", disabled: index >= items.count - 1) {
                appState.moveChecklistItems(tripID: tripID, from: IndexSet(integer: index), to: index + 2)
                Haptics.selection(enabled: appState.settings.hapticsEnabled)
            }
            iconButton("pencil", label: "Переименовать пункт", identifier: "checklist.item.\(index).rename", disabled: false, tint: Theme.accent) {
                renameText = item.title
                activeAlert = .rename(id: item.id, title: item.title)
            }
            iconButton("trash", label: "Удалить пункт", identifier: "checklist.item.\(index).delete", disabled: false, tint: Theme.danger) {
                appState.deleteChecklistItem(tripID: tripID, itemID: item.id)
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .warning)
            }
        }
    }

    private func iconButton(_ systemName: String, label: String, identifier: String, disabled: Bool, tint: Color = Theme.accent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.caption.weight(.bold))
                .foregroundStyle(disabled ? Theme.textTertiary.opacity(0.45) : tint)
                .frame(width: 32, height: 32)
                .background((disabled ? Theme.surfaceMuted : tint.opacity(0.10)), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

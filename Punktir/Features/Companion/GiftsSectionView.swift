import SwiftUI

/// Список подарков поездки: статусы, стоимость, магазин и заметки. Покупка
/// подарка предлагает добавить фактическую сумму в расходы; если предложение
/// возникло во время открытого редактора, оно откладывается до закрытия листа
/// и затем показывается из корня приложения.
struct GiftsSectionView: View {
    let tripID: UUID

    @EnvironmentObject private var appState: AppState

    @State private var editorTarget: GiftEditorTarget?
    @State private var pendingDelete: Gift?
    @State private var deferredPrompt: GiftExpensePrompt?

    private var trip: Trip? { appState.trip(id: tripID) }

    var body: some View {
        if let trip {
            VStack(alignment: .leading, spacing: 16) {
                summaryCard(trip: trip)
                if trip.gifts.isEmpty {
                    CardShell(padding: 16) {
                        EmptyStateCard(
                            icon: "gift.fill",
                            title: "Список подарков пока пуст",
                            message: "Добавьте, кому и что вы хотите подарить. Запланированные и нужные к покупке подарки учитываются в свободном остатке бюджета, а купленные — в фактических расходах.",
                            actionTitle: "Добавить подарок",
                            action: { editorTarget = GiftEditorTarget(tripID: tripID, gift: nil) }
                        )
                    }
                } else {
                    ForEach(Array(trip.gifts.indices), id: \.self) { index in
                        giftCard(gift: trip.gifts[index], index: index, trip: trip)
                    }
                }
            }
            .sheet(item: $editorTarget) { target in
                GiftEditorSheet(tripID: target.tripID, gift: target.gift) { prompt in
                    receiveDeferredPrompt(prompt)
                }
                .environmentObject(appState)
            }
            .alert(item: $pendingDelete) { gift in
                Alert(
                    title: Text("Удалить подарок?"),
                    message: Text(deleteMessage(for: gift)),
                    primaryButton: .destructive(Text("Удалить")) {
                        appState.deleteGift(tripID: tripID, giftID: gift.id)
                        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .warning)
                    },
                    secondaryButton: .cancel(Text("Отмена"))
                )
            }
            .onDisappear {
                if let prompt = deferredPrompt {
                    deferredPrompt = nil
                    appState.giftExpensePrompt = prompt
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

    // MARK: - Summary

    private func summaryCard(trip: Trip) -> some View {
        let summary = BudgetService.summary(for: trip)
        let bought = trip.gifts.filter { $0.status == .bought }.count
        let needToBuy = trip.gifts.filter { $0.status == .needToBuy }.count
        let planned = trip.gifts.filter { $0.status == .planned }.count
        let postponed = trip.gifts.filter { $0.status == .postponed }.count
        return CardShell(padding: 18, tint: Theme.violet.opacity(0.3)) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Подарки",
                    subtitle: "Планы и покупки в одном списке; суммы не выдумываются — вы указываете их сами",
                    icon: "gift.fill"
                )
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                    StatTile(title: "Куплено", value: "\(bought) из \(trip.gifts.count)", icon: "checkmark.seal.fill", tint: Theme.positive)
                    StatTile(title: "В планах", value: Money.format(summary.planned), icon: "calendar.badge.clock", tint: Theme.violet)
                }
                FlowLayout(spacing: 6) {
                    TagPill(text: "Запланировано: \(planned)", tint: Theme.accent)
                    TagPill(text: "Нужно купить: \(needToBuy)", tint: Theme.warning)
                    TagPill(text: "Отложено: \(postponed)", tint: Theme.textSecondary)
                }
                Button {
                    editorTarget = GiftEditorTarget(tripID: tripID, gift: nil)
                } label: {
                    Label("Добавить подарок", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .prominentAction()
                .accessibilityIdentifier("companion.gift.add")
                Text("«Запланировано» и «Нужно купить» уменьшают свободный остаток бюджета. «Куплено» без связанного расхода не считается потраченным, пока вы не подтвердите фактическую сумму; «Отложено» не влияет на бюджет.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Gift card

    private func giftCard(gift: Gift, index: Int, trip: Trip) -> some View {
        let linkedExpense = gift.linkedExpenseID.flatMap { id in trip.expenses.first(where: { $0.id == id }) }
        return CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    IconBadge(systemName: gift.status.icon, tint: tint(for: gift.status), size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(gift.title)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(gift.recipient)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Text(gift.estimatedCost > 0 ? Money.format(gift.estimatedCost) : "Цена не указана")
                        .font(.system(.subheadline, design: .rounded, weight: .heavy))
                        .foregroundStyle(gift.estimatedCost > 0 ? Theme.textPrimary : Theme.textTertiary)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }

                FlowLayout(spacing: 6) {
                    TagPill(text: gift.status.title, icon: gift.status.icon, tint: tint(for: gift.status))
                    if !gift.shop.isEmpty {
                        TagPill(text: gift.shop, icon: "bag.fill", tint: Theme.textSecondary)
                    }
                    if let linkedExpense {
                        TagPill(text: "В расходах: \(Money.format(linkedExpense.amount))", icon: "checkmark.circle.fill", tint: Theme.positive)
                    } else if gift.status == .bought {
                        TagPill(text: "Расход не добавлен", icon: "banknote", tint: Theme.warning)
                    }
                }

                if !gift.note.isEmpty {
                    Text(gift.note)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let linkedExpense {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.positive)
                            .padding(.top, 2)
                        Text("В бюджете учтено \(Money.format(linkedExpense.amount)) по этому подарку. Чтобы изменить сумму, смените статус на другой и снова на «Куплено» или измените подарок с другим статусом.")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 8) {
                    Menu {
                        ForEach(GiftStatus.allCases) { item in
                            Button {
                                appState.setGiftStatus(tripID: tripID, giftID: gift.id, status: item)
                                Haptics.selection(enabled: appState.settings.hapticsEnabled)
                            } label: {
                                Label(item.title, systemImage: item.icon)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.swap")
                                .font(.caption.weight(.bold))
                            Text("Статус")
                                .font(.system(.caption, design: .rounded, weight: .bold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .heavy))
                        }
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.accent.opacity(0.11), in: Capsule())
                    }
                    .accessibilityLabel("Изменить статус подарка \(gift.title)")
                    .accessibilityIdentifier("companion.gift.status.\(index)")

                    ChipActionButton(title: "Изменить", icon: "pencil", tint: Theme.accent) {
                        editorTarget = GiftEditorTarget(tripID: tripID, gift: gift)
                    }
                    .accessibilityIdentifier("companion.gift.edit.\(index)")

                    ChipActionButton(title: "Удалить", icon: "trash", tint: Theme.danger, role: .destructive) {
                        pendingDelete = gift
                    }
                    .accessibilityIdentifier("companion.gift.delete.\(index)")

                    Spacer(minLength: 0)
                }

                if gift.status == .postponed {
                    Text("Отложенные подарки не учитываются в свободном остатке бюджета. Верните статус, когда вернётесь к покупке.")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func tint(for status: GiftStatus) -> Color {
        switch status {
        case .planned: return Theme.accent
        case .needToBuy: return Theme.warning
        case .bought: return Theme.positive
        case .postponed: return Theme.textSecondary
        }
    }

    private func deleteMessage(for gift: Gift) -> String {
        if gift.linkedExpenseID != nil {
            return "Подарок «\(gift.title)» для \(gift.recipient) и связанный расход на эту покупку будут удалены из поездки. Это действие нельзя отменить."
        }
        return "Подарок «\(gift.title)» для \(gift.recipient) будет удалён из списка. Это действие нельзя отменить."
    }

    // MARK: - Deferred expense prompt

    private func receiveDeferredPrompt(_ prompt: GiftExpensePrompt?) {
        guard let prompt else { return }
        deferredPrompt = prompt
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard deferredPrompt?.id == prompt.id else { return }
            deferredPrompt = nil
            appState.giftExpensePrompt = prompt
        }
    }
}

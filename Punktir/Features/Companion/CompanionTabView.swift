import SwiftUI

/// Разделы вкладки «Компаньон»: бюджет и расходы, подарки, сборы и дневник.
/// Все данные принадлежат активной поездке и сохраняются локально.
enum CompanionSection: String, CaseIterable, Identifiable, Hashable {
    case budget
    case gifts
    case checklist
    case diary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .budget: return "Бюджет"
        case .gifts: return "Подарки"
        case .checklist: return "Сборы"
        case .diary: return "Дневник"
        }
    }

    var icon: String {
        switch self {
        case .budget: return "banknote.fill"
        case .gifts: return "gift.fill"
        case .checklist: return "checklist"
        case .diary: return "book.fill"
        }
    }
}

/// Вкладка «Компаньон»: hero-карточка поездки со сводкой и отправкой текста
/// близким, переключатель разделов и выбранный раздел.
struct CompanionTabView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.motionSettings) private var motion

    @State private var section: CompanionSection = .budget
    @State private var showSettings = false

    var body: some View {
        Group {
            if let trip = appState.activeTrip {
                content(trip)
            } else {
                noTripContent
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(appState)
        }
    }

    private func content(_ trip: Trip) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heroCard(trip)
                sectionPicker
                switch section {
                case .budget:
                    BudgetSectionView(tripID: trip.id)
                case .gifts:
                    GiftsSectionView(tripID: trip.id)
                case .checklist:
                    ChecklistSectionView(tripID: trip.id)
                case .diary:
                    DiarySectionView(tripID: trip.id)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 28)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            appState.reconcilePhases()
        }
    }

    private var noTripContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                EmptyStateCard(
                    icon: "heart.text.square.fill",
                    title: "Компаньон появится вместе с поездкой",
                    message: "Создайте поездку на вкладке «Маршрут» — здесь появятся бюджет и расходы, список подарков, сборы и дневник с фотографиями.",
                    actionTitle: "К маршруту",
                    action: { appState.selectedTab = .route }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Hero

    private func heroCard(_ trip: Trip) -> some View {
        let budget = BudgetService.summary(for: trip)
        let stats = SummaryTextBuilder.stats(for: trip)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("КОМПАНЬОН В ПОЕЗДКЕ")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.72))
                    Text(trip.title)
                        .font(.system(.title2, design: .rounded, weight: .heavy))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("companion.tripTitle")
                    Text("\(trip.phase.title) · \(DateFormatters.dayWithWeekday.string(from: trip.outboundDate)) — \(DateFormatters.dayWithWeekday.string(from: trip.returnDate))")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                heroIconButton("gearshape.fill", label: "Настройки", identifier: "companion.openSettings") {
                    showSettings = true
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    heroPill(icon: "banknote.fill", text: budget.isOverBudget ? "Перерасход \(Money.format(-budget.available))" : "Свободно \(Money.format(budget.available))")
                    heroPill(icon: "cart.fill", text: "Потрачено \(Money.format(budget.spent))")
                }
                VStack(alignment: .leading, spacing: 6) {
                    heroPill(icon: "banknote.fill", text: budget.isOverBudget ? "Перерасход \(Money.format(-budget.available))" : "Свободно \(Money.format(budget.available))")
                    heroPill(icon: "cart.fill", text: "Потрачено \(Money.format(budget.spent))")
                }
            }

            FlowLayout(spacing: 8) {
                heroPill(icon: "gift.fill", text: "Подарки \(stats.giftsBought)/\(stats.giftsTotal)")
                heroPill(icon: "checklist", text: "Сборы \(stats.checklistDone)/\(stats.checklistTotal)")
                heroPill(icon: "book.fill", text: "Дневник \(stats.diaryCount)")
            }

            HairlineDivider()
                .background(Color.white.opacity(0.18))

            ShareLink(item: SummaryTextBuilder.text(for: trip, stations: appState.allStations)) {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.footnote.weight(.bold))
                    Text("Отправить сводку близким")
                        .font(.system(.footnote, design: .rounded, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .padding(.horizontal, 10)
                .background(Color.white.opacity(0.16), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("companion.share")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Theme.violet, Theme.accent, Theme.cyan],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        }
        .shadow(color: Theme.violet.opacity(0.28), radius: 20, y: 10)
    }

    private func heroPill(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
            Text(text)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.15), in: Capsule())
    }

    private func heroIconButton(_ icon: String, label: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.white.opacity(0.16), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Sections

    private var sectionPicker: some View {
        FlowLayout(spacing: 8) {
            ForEach(CompanionSection.allCases) { item in
                FilterChip(
                    title: item.title,
                    icon: item.icon,
                    isSelected: section == item,
                    tint: section == item ? tint(for: item) : Theme.accent
                ) {
                    select(item)
                }
                .accessibilityIdentifier("companion.section.\(item.rawValue)")
            }
        }
    }

    private func tint(for item: CompanionSection) -> Color {
        switch item {
        case .budget: return Theme.positive
        case .gifts: return Theme.violet
        case .checklist: return Theme.accent
        case .diary: return Theme.warning
        }
    }

    private func select(_ newSection: CompanionSection) {
        guard section != newSection else { return }
        Haptics.selection(enabled: appState.settings.hapticsEnabled)
        if motion.animationsEnabled {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                section = newSection
            }
        } else {
            section = newSection
        }
    }
}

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
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Компаньон").font(.largeTitle.weight(.bold))
                Text(trip.title).font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("companion.tripTitle")
            }
            Spacer()
            CircleIconButton(systemName: "gearshape", accessibilityLabel: "Настройки") {
                showSettings = true
            }.accessibilityIdentifier("companion.openSettings")
        }.padding(.vertical, 12)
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

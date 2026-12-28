import SwiftUI

/// Идентификатор листа редактора поездки: позволяет открыть форму как для
/// создания новой поездки (`trip == nil`), так и для редактирования текущей.
struct TripEditorTarget: Identifiable {
    let id = UUID()
    let trip: Trip?
}

/// Список всех поездок: переключение активной, создание новой и удаление.
/// Переключение честно завершает Live Activity прежней поездки и запускает
/// сопровождение новой по её текущему этапу.
struct TripSwitcherSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var editorTarget: TripEditorTarget?
    @State private var pendingDelete: Trip?
    @State private var showDeleteAlert = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button {
                        editorTarget = TripEditorTarget(trip: nil)
                    } label: {
                        Label("Новая поездка", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("tripSwitcher.add")

                    if appState.sortedTrips.isEmpty {
                        EmptyStateCard(
                            icon: "suitcase.fill",
                            title: "Поездок нет",
                            message: "Создайте поездку, чтобы искать маршруты и собирать бюджет, подарки, сборы и дневник."
                        )
                    } else {
                        ForEach(Array(appState.sortedTrips.enumerated()), id: \.element.id) { index, trip in
                            tripRow(trip, index: index)
                        }
                    }

                    Text("Переключение поездки меняет активное сопровождение: прежняя Live Activity завершается, а для новой она запускается по её этапу и настройкам. Завершённые поездки остаются в архиве ниже активных.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 26)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Мои поездки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("tripSwitcher.done")
                }
            }
            .alert("Удалить поездку?", isPresented: $showDeleteAlert, presenting: pendingDelete) { trip in
                Button("Отмена", role: .cancel) {
                    pendingDelete = nil
                }
                Button("Удалить", role: .destructive) {
                    appState.deleteTrip(trip.id)
                    pendingDelete = nil
                }
            } message: { trip in
                Text("«\(trip.title)» будет удалена вместе с расходами, подарками, сборами, дневником, фотографиями и планом прогулки. Это действие нельзя отменить.")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(item: $editorTarget) { target in
            TripEditorSheet(trip: target.trip, settings: appState.settings)
                .environmentObject(appState)
        }
    }

    private func tripRow(_ trip: Trip, index: Int) -> some View {
        let isActive = appState.activeTripID == trip.id
        return CardShell(padding: 16, tint: isActive ? Theme.accent.opacity(0.5) : nil) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(trip.title)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(appState.stationName(id: trip.originStationID)) → \(appState.stationName(id: trip.destinationStationID))")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        Text("Туда \(DateFormatters.dayWithWeekday.string(from: trip.outboundDate)) · обратно \(DateFormatters.dayWithWeekday.string(from: trip.returnDate))")
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    if isActive {
                        TagPill(text: "Активная", icon: "checkmark.circle.fill", tint: Theme.accent, filled: true)
                    }
                }

                FlowLayout(spacing: 6) {
                    TagPill(text: trip.phase.title, icon: trip.phase.icon, tint: trip.phase.tint)
                    if trip.ticketPurchased {
                        TagPill(text: "Билеты: \(Money.format(trip.ticketAmount))", icon: "ticket.fill", tint: Theme.positive)
                    } else if trip.selectedRoute != nil {
                        TagPill(text: "Маршрут выбран", icon: "checkmark.circle", tint: Theme.accent)
                    } else {
                        TagPill(text: "Маршрут не выбран", icon: "map", tint: Theme.textSecondary)
                    }
                    TagPill(text: "Бюджет \(Money.format(trip.budgetTotal))", icon: "banknote", tint: Theme.violet)
                }

                HStack(spacing: 10) {
                    if isActive {
                        Label("Открыта сейчас", systemImage: "checkmark.seal.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Button {
                            Haptics.selection(enabled: appState.settings.hapticsEnabled)
                            appState.switchTrip(to: trip.id)
                            dismiss()
                        } label: {
                            Label("Открыть", systemImage: "arrow.right.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .secondaryAction()
                        .accessibilityIdentifier("tripSwitcher.select.\(index)")
                    }

                    Button(role: .destructive) {
                        pendingDelete = trip
                        showDeleteAlert = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.danger)
                            .frame(width: 46, height: 46)
                            .glassSurface(in: Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Удалить поездку \(trip.title)")
                    .accessibilityIdentifier("tripSwitcher.delete.\(index)")
                }
            }
        }
        .accessibilityIdentifier("tripSwitcher.row.\(index)")
    }
}

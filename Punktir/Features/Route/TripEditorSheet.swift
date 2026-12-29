import SwiftUI

struct TripEditorSheet: View {
    let editingTripID: UUID?
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var originID: String
    @State private var destinationID: String
    @State private var outboundDate: Date
    @State private var returnDate: Date
    @State private var sameDay: Bool
    @State private var minimumTransfer: Int
    @State private var picker: StationField?

    private enum StationField: String, Identifiable {
        case origin, destination
        var id: String { rawValue }
    }

    init(trip: Trip?, settings: AppSettings) {
        editingTripID = trip?.id
        let dates = DefaultTripFactory.suggestedDates()
        _originID = State(initialValue: trip?.originStationID ?? settings.defaultOriginStationID)
        _destinationID = State(initialValue: trip?.destinationStationID ?? settings.defaultDestinationStationID)
        _outboundDate = State(initialValue: trip?.outboundDate ?? dates.outbound)
        _returnDate = State(initialValue: trip?.returnDate ?? dates.returnDate)
        _sameDay = State(initialValue: BelarusTime.dayKey(trip?.outboundDate ?? dates.outbound) == BelarusTime.dayKey(trip?.returnDate ?? dates.returnDate))
        _minimumTransfer = State(initialValue: trip?.minimumTransferMinutes ?? settings.minimumTransferMinutes)
    }

    private var trip: Trip? { editingTripID.flatMap { appState.trip(id: $0) } }
    private var locked: Bool { trip.map { !$0.isEditablePlanning } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    stationRow("Откуда", id: originID, field: .origin)
                    stationRow("Куда", id: destinationID, field: .destination)
                    Button {
                        swap(&originID, &destinationID)
                    } label: {
                        Label("Поменять местами", systemImage: "arrow.up.arrow.down")
                    }
                }
                Section {
                    DatePicker("Туда", selection: $outboundDate, displayedComponents: .date)
                        .accessibilityIdentifier("tripEditor.outboundDate")
                    Toggle("Обратно в тот же день", isOn: $sameDay)
                    if !sameDay {
                        DatePicker("Обратно", selection: $returnDate, in: outboundDate..., displayedComponents: .date)
                            .accessibilityIdentifier("tripEditor.returnDate")
                    }
                } footer: {
                    Text("Время поездов — по Беларуси.")
                }
                Section {
                    DisclosureGroup("Пересадки") {
                        Stepper("Запас: \(minimumTransfer) мин", value: $minimumTransfer, in: 10...90, step: 5)
                    }
                }
                if locked {
                    Section {
                        Text("Билеты подтверждены. Чтобы изменить поездку, сначала отмените подтверждение в маршруте.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(locked)
            .navigationTitle(editingTripID == nil ? "Новая поездка" : "Куда поедем?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { save() }
                        .disabled(locked || originID == destinationID)
                        .accessibilityIdentifier("tripEditor.save")
                }
            }
            .sheet(item: $picker) { field in
                StationPickerSheet(title: field == .origin ? "Откуда" : "Куда") { station in
                    if field == .origin { originID = station.id }
                    else { destinationID = station.id }
                }
                .environmentObject(appState)
            }
            .onChange(of: outboundDate) { _, value in
                if returnDate < value { returnDate = value }
            }
        }
    }

    private func stationRow(_ title: String, id: String, field: StationField) -> some View {
        Button { picker = field } label: {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(appState.stationName(id: id)).foregroundStyle(Theme.textPrimary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }.padding(.vertical, 4)
        }
        .accessibilityIdentifier("tripEditor.\(field.rawValue)")
    }

    private func save() {
        guard !locked, originID != destinationID else { return }
        let back = sameDay ? outboundDate : max(outboundDate, returnDate)
        if let editingTripID {
            guard appState.updateTripPlanning(
                tripID: editingTripID, title: "", originID: originID, destinationID: destinationID,
                outboundDate: outboundDate, returnDate: back,
                budget: trip?.budgetTotal ?? appState.settings.defaultBudget,
                minimumTransferMinutes: minimumTransfer,
                preferredReturnHour: trip?.preferredReturnHour ?? appState.settings.preferredReturnHour,
                preferredReturnMinute: trip?.preferredReturnMinute ?? appState.settings.preferredReturnMinute
            ) else { return }
        } else {
            appState.createTrip(
                title: "", originID: originID, destinationID: destinationID,
                outboundDate: outboundDate, returnDate: back, budget: appState.settings.defaultBudget,
                minimumTransferMinutes: minimumTransfer,
                preferredReturnHour: appState.settings.preferredReturnHour,
                preferredReturnMinute: appState.settings.preferredReturnMinute
            )
        }
        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
        dismiss()
    }
}

import SwiftUI

/// Создание новой поездки или редактирование параметров планирования.
/// После подтверждения билетов параметры блокируются, чтобы не рассинхронизировать
/// выбранный маршрут, расходы и напоминания.
struct TripEditorSheet: View {
    let editingTripID: UUID?

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var originID: String
    @State private var destinationID: String
    @State private var outboundDate: Date
    @State private var returnDate: Date
    @State private var budgetText: String
    @State private var minimumTransfer: Int
    @State private var preferredReturnHour: Int
    @State private var preferredReturnMinute: Int
    @State private var validationMessage: String?

    init(trip: Trip?, settings: AppSettings) {
        editingTripID = trip?.id
        let dates = DefaultTripFactory.suggestedDates()
        _title = State(initialValue: trip?.title ?? "")
        _originID = State(initialValue: trip?.originStationID ?? settings.defaultOriginStationID)
        _destinationID = State(initialValue: trip?.destinationStationID ?? settings.defaultDestinationStationID)
        _outboundDate = State(initialValue: trip?.outboundDate ?? dates.outbound)
        _returnDate = State(initialValue: trip?.returnDate ?? dates.returnDate)
        _budgetText = State(initialValue: String(format: "%.0f", trip?.budgetTotal ?? settings.defaultBudget))
        _minimumTransfer = State(initialValue: trip?.minimumTransferMinutes ?? settings.minimumTransferMinutes)
        _preferredReturnHour = State(initialValue: trip?.preferredReturnHour ?? settings.preferredReturnHour)
        _preferredReturnMinute = State(initialValue: trip?.preferredReturnMinute ?? settings.preferredReturnMinute)
    }

    private var editingTrip: Trip? {
        guard let editingTripID else { return nil }
        return appState.trip(id: editingTripID)
    }

    private var isEditing: Bool { editingTripID != nil }
    private var isLocked: Bool {
        guard let editingTrip else { return false }
        return !editingTrip.isEditablePlanning
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isLocked {
                        NoticeBanner(
                            text: "Билеты уже подтверждены — параметры планирования заблокированы. Бюджет можно изменить во вкладке «Компаньон», а маршрут — заменить до отправления.",
                            icon: "lock.fill",
                            tint: Theme.warning
                        )
                    }

                    CardShell {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Название и маршрут", icon: "point.topleft.down.to.point.bottomright.curvepath.fill")
                            AppTextField(title: "Название поездки", placeholder: "Например, Новогодняя поездка", text: $title, icon: "textformat")
                                .disabled(isLocked)
                                .accessibilityIdentifier("tripEditor.title")
                            stationPicker(title: "Откуда", selection: $originID, identifier: "tripEditor.origin")
                            stationPicker(title: "Куда", selection: $destinationID, identifier: "tripEditor.destination")
                            if originID == destinationID {
                                NoticeBanner(text: "Станции отправления и назначения должны различаться.", icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                            }
                        }
                    }

                    CardShell {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Даты", subtitle: "День отправления туда и день обратного поезда.", icon: "calendar")
                            HStack(spacing: 12) {
                                datePickerBox(title: "Туда", selection: $outboundDate, identifier: "tripEditor.outboundDate")
                                datePickerBox(title: "Обратно", selection: $returnDate, identifier: "tripEditor.returnDate")
                            }
                            Text("Расписание и обратный отсчёт используют часовой пояс Беларуси (Europe/Minsk).")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .disabled(isLocked)

                    CardShell {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Бюджет и пересадки", icon: "banknote.fill")
                            AppNumberField(title: "Общий бюджет поездки", placeholder: "300", text: $budgetText, icon: "banknote.fill", suffix: "BYN")
                                .disabled(isLocked)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Минимальный запас пересадки")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text("Короче этого времени варианты не предлагаются")
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer(minLength: 8)
                                Stepper("", value: $minimumTransfer, in: 10...90, step: 5)
                                    .labelsHidden()
                                Text("\(minimumTransfer) мин")
                                    .font(.system(.subheadline, design: .rounded, weight: .bold).monospacedDigit())
                                    .foregroundStyle(Theme.accent)
                                    .frame(minWidth: 58, alignment: .trailing)
                            }
                        }
                    }
                    .disabled(isLocked)

                    CardShell {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Ориентир возвращения", subtitle: "Время, к которому удобно вернуться домой. Влияет на сортировку и подсказки, но не отсекает поезда.", icon: "clock.badge.checkmark")
                            HStack {
                                Text("Часы")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                Spacer()
                                Stepper("", value: $preferredReturnHour, in: 0...23)
                                    .labelsHidden()
                                Text(String(format: "%02d", preferredReturnHour))
                                    .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())
                                    .foregroundStyle(Theme.accent)
                                    .frame(minWidth: 34, alignment: .trailing)
                            }
                            HStack {
                                Text("Минуты")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                Spacer()
                                Stepper("", value: $preferredReturnMinute, in: 0...55, step: 5)
                                    .labelsHidden()
                                Text(String(format: "%02d", preferredReturnMinute))
                                    .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())
                                    .foregroundStyle(Theme.accent)
                                    .frame(minWidth: 34, alignment: .trailing)
                            }
                            Text("Ориентир: \(String(format: "%02d:%02d", preferredReturnHour, preferredReturnMinute))")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .disabled(isLocked)

                    if isEditing && !isLocked {
                        NoticeBanner(
                            text: "Если изменить станции или даты, выбранный маршрут будет сброшен — его нужно будет выбрать заново из нового расписания.",
                            icon: "arrow.triangle.2.circlepath",
                            tint: Theme.warning
                        )
                    }

                    if let validationMessage {
                        NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.danger)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 26)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .navigationTitle(isEditing ? "Параметры поездки" : "Новая поездка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isEditing ? "Сохранить" : "Создать") { save() }
                        .font(.headline)
                        .foregroundStyle(isLocked ? Theme.textTertiary : Theme.accent)
                        .disabled(isLocked)
                        .accessibilityIdentifier("tripEditor.save")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: outboundDate) { _, newValue in
            if returnDate < newValue {
                returnDate = newValue
            }
        }
    }

    private func stationPicker(title: String, selection: Binding<String>, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            Picker(title, selection: selection) {
                ForEach(appState.allStations) { station in
                    Text("\(station.name) · код \(station.expressCode)").tag(station.id)
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            }
            .disabled(isLocked)
            .accessibilityIdentifier(identifier)
        }
    }

    private func datePickerBox(title: String, selection: Binding<Date>, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            DatePicker(title, selection: selection, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(Theme.accent)
                .accessibilityIdentifier(identifier)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        }
    }

    private func save() {
        guard !isLocked else { return }
        guard originID != destinationID else {
            validationMessage = "Станция отправления и назначения должны различаться."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        guard let budget = AppNumberField.parse(budgetText), budget >= 0 else {
            validationMessage = "Введите бюджет числом не меньше нуля, например 300."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        validationMessage = nil
        if let editingTripID {
            let ok = appState.updateTripPlanning(
                tripID: editingTripID,
                title: title,
                originID: originID,
                destinationID: destinationID,
                outboundDate: outboundDate,
                returnDate: max(outboundDate, returnDate),
                budget: budget,
                minimumTransferMinutes: minimumTransfer,
                preferredReturnHour: preferredReturnHour,
                preferredReturnMinute: preferredReturnMinute
            )
            if ok {
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
                dismiss()
            }
        } else {
            appState.createTrip(
                title: title,
                originID: originID,
                destinationID: destinationID,
                outboundDate: outboundDate,
                returnDate: max(outboundDate, returnDate),
                budget: budget,
                minimumTransferMinutes: minimumTransfer,
                preferredReturnHour: preferredReturnHour,
                preferredReturnMinute: preferredReturnMinute
            )
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
            dismiss()
        }
    }
}

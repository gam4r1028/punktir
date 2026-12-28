import SwiftUI
import CoreLocation

/// Редактор плана прогулки: порядок остановок, отметка «посещено», личные
/// заметки (сохраняются по кнопке или Return, а не на каждое нажатие) и очистка.
struct WalkPlanSheet: View {
    let tripID: UUID

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var showClearConfirm = false

    private var trip: Trip? { appState.trip(id: tripID) }
    private var stops: [WalkPlanStop] { trip?.sortedWalkPlan ?? [] }
    private var startCoordinate: CLLocationCoordinate2D? {
        guard let destinationID = trip?.destinationStationID else { return nil }
        return appState.station(id: destinationID)?.coordinate
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let trip {
                        summaryCard(stops: stops)
                        if stops.isEmpty {
                            EmptyStateCard(
                                icon: "figure.walk",
                                title: "План прогулки пока пуст",
                                message: "Добавляйте места из списка рядом с картой или из избранного. Остановки сохраняются в поездке и доступны без сети; порядок можно менять, а к каждой остановке — оставить заметку.",
                                actionTitle: "Закрыть",
                                action: { dismiss() }
                            )
                        } else {
                            NoticeBanner(
                                text: "Стрелки меняют порядок остановок. Заметка сохраняется кнопкой «Сохранить» или клавишей Return. Оценка пути — по прямой от вокзала \(appState.stationName(id: trip.destinationStationID)); реальный пеший маршрут по улицам строится на карте.",
                                icon: "info.circle.fill",
                                tint: Theme.accent
                            )
                            ForEach(stops) { stop in
                                if let index = stops.firstIndex(where: { $0.id == stop.id }) {
                                    WalkStopRow(
                                        stop: stop,
                                        number: index + 1,
                                        total: stops.count,
                                        onToggleVisited: {
                                            appState.toggleWalkStopVisited(tripID: tripID, stopID: stop.id)
                                            Haptics.selection(enabled: appState.settings.hapticsEnabled)
                                        },
                                        onMoveUp: {
                                            guard index > 0 else { return }
                                            appState.moveWalkStops(tripID: tripID, from: IndexSet(integer: index), to: index - 1)
                                            Haptics.selection(enabled: appState.settings.hapticsEnabled)
                                        },
                                        onMoveDown: {
                                            guard index < stops.count - 1 else { return }
                                            appState.moveWalkStops(tripID: tripID, from: IndexSet(integer: index), to: index + 2)
                                            Haptics.selection(enabled: appState.settings.hapticsEnabled)
                                        },
                                        onDelete: {
                                            appState.removeWalkStop(tripID: tripID, stopID: stop.id)
                                        },
                                        onSaveNote: { text in
                                            appState.updateWalkStopNote(tripID: tripID, stopID: stop.id, note: text)
                                            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
                                        }
                                    )
                                }
                            }

                            Button(role: .destructive) {
                                showClearConfirm = true
                            } label: {
                                Label("Очистить план прогулки", systemImage: "trash.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .secondaryAction()
                            .accessibilityIdentifier("walkPlan.clear")
                        }
                    } else {
                        NoticeBanner(
                            text: "Поездка не найдена. Возможно, она была удалена или заменена импортом резервной копии.",
                            icon: "exclamationmark.triangle.fill",
                            tint: Theme.warning
                        )
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("План прогулки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("walkPlan.done")
                }
            }
            .alert("Очистить план прогулки?", isPresented: $showClearConfirm) {
                Button("Отмена", role: .cancel) {}
                Button("Очистить", role: .destructive) {
                    appState.clearWalkPlan(tripID: tripID)
                }
            } message: {
                Text("Все остановки, заметки и отметки «посещено» будут удалены. Избранные места и сама поездка останутся на месте.")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func summaryCard(stops: [WalkPlanStop]) -> some View {
        let summary = WalkPlanCalculator.summary(stops: stops, start: startCoordinate)
        return CardShell(padding: 16, tint: Theme.violet.opacity(0.25)) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "План прогулки",
                    subtitle: stops.isEmpty
                        ? "Добавьте места с карты или из избранного"
                        : "Остановок: \(summary.stopsCount) · посещено \(summary.visitedCount)",
                    icon: "figure.walk"
                )
                if !stops.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        StatTile(title: "По прямой", value: summary.distanceText, icon: "ruler", tint: Theme.violet)
                        StatTile(title: "Оценка ходьбы", value: summary.timeText, icon: "clock.fill", tint: Theme.positive)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Пройдено остановок")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                            Spacer(minLength: 4)
                            Text("\(summary.visitedCount) из \(summary.stopsCount)")
                                .font(.system(.caption, design: .rounded, weight: .bold))
                                .foregroundStyle(Theme.positive)
                                .monospacedDigit()
                        }
                        LinearProgressBar(
                            value: stops.isEmpty ? 0 : Double(summary.visitedCount) / Double(stops.count),
                            tint: Theme.positive,
                            height: 7
                        )
                    }
                }
            }
        }
    }
}

/// Строка остановки со своим черновиком заметки. Ключ списка — `stop.id`,
/// поэтому состояние черновика следует за остановкой при изменении порядка.
private struct WalkStopRow: View {
    let stop: WalkPlanStop
    let number: Int
    let total: Int
    let onToggleVisited: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void
    let onSaveNote: (String) -> Void

    @EnvironmentObject private var appState: AppState
    @State private var noteDraft: String
    @State private var showsSavedFlash = false

    init(
        stop: WalkPlanStop,
        number: Int,
        total: Int,
        onToggleVisited: @escaping () -> Void,
        onMoveUp: @escaping () -> Void,
        onMoveDown: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onSaveNote: @escaping (String) -> Void
    ) {
        self.stop = stop
        self.number = number
        self.total = total
        self.onToggleVisited = onToggleVisited
        self.onMoveUp = onMoveUp
        self.onMoveDown = onMoveDown
        self.onDelete = onDelete
        self.onSaveNote = onSaveNote
        _noteDraft = State(initialValue: stop.note)
    }

    private var isNoteDirty: Bool {
        noteDraft.trimmingCharacters(in: .whitespacesAndNewlines) != stop.note
    }

    var body: some View {
        CardShell(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Button(action: onToggleVisited) {
                        ZStack {
                            Circle()
                                .fill((stop.isVisited ? Theme.positive : Theme.violet).opacity(0.16))
                            if stop.isVisited {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(Theme.positive)
                            } else {
                                Text("\(number)")
                                    .font(.system(.subheadline, design: .rounded, weight: .heavy))
                                    .foregroundStyle(Theme.violet)
                                    .monospacedDigit()
                            }
                        }
                        .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(stop.isVisited ? "Снять отметку «посещено» с остановки \(number)" : "Отметить остановку \(number) посещённой")
                    .accessibilityIdentifier("walkPlan.stop.\(number - 1).visited")

                    VStack(alignment: .leading, spacing: 2) {
                        Text(stop.name)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(stop.isVisited ? Theme.textSecondary : Theme.textPrimary)
                            .strikethrough(stop.isVisited, color: Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(stop.address)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 4) {
                            Image(systemName: stop.category.icon)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(stop.category.tint)
                            Text(stop.category.singularTitle)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(stop.category.tint)
                            if stop.isVisited {
                                Text("· посещено")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.positive)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    iconButton("arrow.up", label: "Поднять остановку \(number) выше", identifier: "walkPlan.stop.\(number - 1).up", disabled: number <= 1, action: onMoveUp)
                    iconButton("arrow.down", label: "Опустить остановку \(number) ниже", identifier: "walkPlan.stop.\(number - 1).down", disabled: number >= total, action: onMoveDown)
                    Spacer(minLength: 0)
                    Button(role: .destructive, action: onDelete) {
                        Label("Удалить", systemImage: "trash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.danger)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Theme.danger.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("walkPlan.stop.\(number - 1).delete")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Заметка")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    HStack(alignment: .center, spacing: 8) {
                        TextField("Что сделать или купить здесь", text: $noteDraft, axis: .vertical)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1...4)
                            .submitLabel(.done)
                            .onSubmit { saveNote() }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Theme.stroke, lineWidth: 1)
                            }
                            .accessibilityIdentifier("walkPlan.stop.\(number - 1).note")

                        Button {
                            saveNote()
                        } label: {
                            Image(systemName: showsSavedFlash ? "checkmark" : "square.and.arrow.down.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(isNoteDirty ? Color.white : Theme.textTertiary)
                                .frame(width: 40, height: 40)
                                .background(isNoteDirty ? Theme.accent : Theme.surfaceMuted, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!isNoteDirty)
                        .accessibilityLabel("Сохранить заметку к остановке \(number)")
                        .accessibilityIdentifier("walkPlan.stop.\(number - 1).noteSave")
                    }
                    if isNoteDirty {
                        Text("Есть несохранённые изменения заметки.")
                            .font(.caption2)
                            .foregroundStyle(Theme.warning)
                    } else if showsSavedFlash {
                        Text("Заметка сохранена.")
                            .font(.caption2)
                            .foregroundStyle(Theme.positive)
                    }
                }
            }
        }
        .onChange(of: stop.note) { _, newValue in
            if !isNoteDirty || newValue == noteDraft.trimmingCharacters(in: .whitespacesAndNewlines) {
                noteDraft = newValue
            }
        }
    }

    private func iconButton(_ systemName: String, label: String, identifier: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.footnote.weight(.bold))
                .foregroundStyle(disabled ? Theme.textTertiary.opacity(0.5) : Theme.accent)
                .frame(width: 38, height: 38)
                .background((disabled ? Theme.surfaceMuted : Theme.accent.opacity(0.11)), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func saveNote() {
        guard isNoteDirty else { return }
        onSaveNote(noteDraft)
        noteDraft = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        showsSavedFlash = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            showsSavedFlash = false
        }
    }
}

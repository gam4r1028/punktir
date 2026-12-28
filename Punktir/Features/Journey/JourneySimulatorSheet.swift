import SwiftUI

/// Локальный симулятор сопровождения. Работает с копией поездки и собственным
/// временем: можно перемотать время к ключевым точкам маршрута и применить
/// ручные отметки, не изменяя `AppState`, бюджет, напоминания и Live Activity.
struct JourneySimulatorSheet: View {
    let stations: [Station]

    @Environment(\.dismiss) private var dismiss

    @State private var simTrip: Trip
    @State private var simNow: Date
    private let originalTrip: Trip

    init(trip: Trip, stations: [Station]) {
        self.stations = stations
        self.originalTrip = trip
        _simTrip = State(initialValue: trip)
        _simNow = State(initialValue: Date())
    }

    private var derivedPhase: TripPhase {
        JourneyEngine.phase(for: simTrip, now: simNow)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    NoticeBanner(
                        text: "Симулятор работает только с локальной копией поездки. Ваши отметки, бюджет, уведомления и настоящая Live Activity не изменяются.",
                        icon: "play.circle.fill",
                        tint: Theme.accent
                    )
                    stateCard
                    timeCard
                    jumpsCard
                    actionsCard
                    resetCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Симулятор поездки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("simulator.done")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - State card

    private var stateCard: some View {
        let phase = derivedPhase
        let event = JourneyEngine.nextEvent(for: simTrip, stations: stations, phase: phase, now: simNow)
        let content = TripActivityContentBuilder.content(
            for: simTrip,
            stations: stations,
            phase: phase,
            now: simNow,
            gpsText: "Симулятор: GPS не используется"
        )
        let primary = JourneyEngine.primaryAction(for: simTrip, phase: phase)
        let progress = simProgress(phase: phase)
        return CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Сейчас в симуляторе",
                    subtitle: DateFormatters.full.string(from: simNow),
                    icon: "clock.arrow.circlepath"
                )

                HStack(alignment: .top, spacing: 10) {
                    IconBadge(systemName: phase.icon, tint: phase.tint, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(phase.title)
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("simulator.phaseTitle")
                        Text(phase.explanatoryText)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Прогресс поездки")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer(minLength: 4)
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .monospacedDigit()
                    }
                    LinearProgressBar(value: progress, tint: phase.tint)
                }

                if let event {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ближайшее событие")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                        HStack(spacing: 8) {
                            Image(systemName: event.icon)
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("\(DateFormatters.dateTime.string(from: event.date)) · \(event.subtitle)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Text(CountdownFormat.text(until: event.date, now: simNow))
                                .font(.system(.subheadline, design: .rounded, weight: .heavy))
                                .foregroundStyle(Theme.accent)
                                .monospacedDigit()
                        }
                    }
                    .padding(12)
                    .background(Theme.surfaceMuted.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    Text(phase == .completed ? "Поездка завершена — ближайших событий нет." : "Ближайших событий по расписанию нет.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }

                if let primary {
                    Button {
                        apply(primary)
                    } label: {
                        Label("Основное действие: \(primary.title)", systemImage: primary.icon)
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("simulator.primaryAction")
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Предпросмотр Live Activity для этого момента")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    LockScreenPreview(content: content, tripTitle: simTrip.title, now: simNow)
                }
            }
        }
    }

    private func simProgress(phase: TripPhase) -> Double {
        if phase == .completed { return 1 }
        guard let route = simTrip.selectedRoute else { return 0 }
        let total = route.returnArrival.timeIntervalSince(route.outboundDeparture)
        guard total > 0 else { return 0 }
        return min(1, max(0, simNow.timeIntervalSince(route.outboundDeparture) / total))
    }

    // MARK: - Time controls

    private var timeCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Время симулятора",
                    subtitle: "Сдвигайте время и смотрите, как этап меняется автоматически по расписанию.",
                    icon: "hourglass"
                )
                Text(DateFormatters.full.string(from: simNow))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
                    .accessibilityIdentifier("simulator.now")
                FlowLayout(spacing: 8) {
                    shiftButton("−1 день", seconds: -86_400)
                    shiftButton("−1 час", seconds: -3_600)
                    shiftButton("−15 мин", seconds: -900)
                    shiftButton("+15 мин", seconds: 900)
                    shiftButton("+1 час", seconds: 3_600)
                    shiftButton("+1 день", seconds: 86_400)
                }
            }
        }
    }

    private func shiftButton(_ title: String, seconds: TimeInterval) -> some View {
        Button {
            simNow = simNow.addingTimeInterval(seconds)
        } label: {
            Text(title)
                .font(.system(.footnote, design: .rounded, weight: .bold))
                .foregroundStyle(Theme.accent)
                .monospacedDigit()
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Theme.accent.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Quick jumps

    private var jumpsCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Ключевые моменты маршрута",
                    subtitle: "Переход к нужному времени. После перехода этап и обратный отсчёт пересчитываются автоматически.",
                    icon: "point.topleft.down.to.point.bottomright.curvepath.fill"
                )
                if jumps.isEmpty {
                    Text("Для выбранного маршрута нет доступных точек.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    ForEach(jumps) { jump in
                        Button {
                            simNow = jump.date
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: jump.icon)
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 30, height: 30)
                                    .background(Theme.accent.opacity(0.12), in: Circle())
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(jump.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(DateFormatters.dateTime.string(from: jump.date))
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                        .monospacedDigit()
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "arrow.right.circle")
                                    .foregroundStyle(Theme.accent)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.surfaceMuted.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("simulator.jump.\(jump.id)")
                    }
                }
            }
        }
    }

    private struct SimulatorJump: Identifiable {
        let id: String
        let title: String
        let icon: String
        let date: Date
    }

    private var jumps: [SimulatorJump] {
        guard let route = simTrip.selectedRoute,
              let firstOut = route.outbound.first,
              let lastOut = route.outbound.last,
              let firstIn = route.inbound.first,
              let lastIn = route.inbound.last else { return [] }
        var items: [SimulatorJump] = []
        items.append(SimulatorJump(
            id: "prepare",
            title: "За 2 часа до отправления",
            icon: "backpack.fill",
            date: firstOut.departure.addingTimeInterval(-2 * 3_600)
        ))
        items.append(SimulatorJump(
            id: "departure",
            title: "Отправление туда",
            icon: "tram.fill",
            date: firstOut.departure.addingTimeInterval(60)
        ))
        if route.outbound.count > 1 {
            items.append(SimulatorJump(
                id: "outboundTransfer",
                title: "Прибытие на пересадку",
                icon: "arrow.triangle.swap",
                date: route.outbound[0].arrival.addingTimeInterval(60)
            ))
            items.append(SimulatorJump(
                id: "outboundSecond",
                title: "Следующий поезд туда",
                icon: "tram.fill",
                date: route.outbound[1].departure.addingTimeInterval(60)
            ))
        }
        items.append(SimulatorJump(
            id: "arrival",
            title: "Прибытие в город",
            icon: "mappin.and.ellipse",
            date: lastOut.arrival.addingTimeInterval(60)
        ))
        let cityStart = lastOut.arrival.addingTimeInterval(JourneyEngine.arrivalGrace + 60)
        let cityEnd = firstIn.departure.addingTimeInterval(-JourneyEngine.returnPreparationLead - 60)
        if cityEnd > cityStart {
            items.append(SimulatorJump(
                id: "city",
                title: "Прогулка по городу",
                icon: "building.2.fill",
                date: cityStart
            ))
        }
        items.append(SimulatorJump(
            id: "returnPrep",
            title: "Пора на вокзал",
            icon: "clock.badge.exclamationmark.fill",
            date: firstIn.departure.addingTimeInterval(-JourneyEngine.returnPreparationLead + 60)
        ))
        items.append(SimulatorJump(
            id: "returnTrain",
            title: "Обратный поезд",
            icon: "tram.fill",
            date: firstIn.departure.addingTimeInterval(60)
        ))
        if route.inbound.count > 1 {
            items.append(SimulatorJump(
                id: "returnTransfer",
                title: "Пересадка обратно",
                icon: "arrow.triangle.swap",
                date: route.inbound[0].arrival.addingTimeInterval(60)
            ))
            items.append(SimulatorJump(
                id: "returnSecond",
                title: "Последний поезд домой",
                icon: "tram.fill",
                date: route.inbound[1].departure.addingTimeInterval(60)
            ))
        }
        items.append(SimulatorJump(
            id: "home",
            title: "Прибытие домой",
            icon: "house.fill",
            date: lastIn.arrival.addingTimeInterval(60)
        ))
        return items
    }

    // MARK: - Manual actions

    private var actionsCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Ручные отметки",
                    subtitle: "Те же действия, что и в реальном сопровождении. Применяются к копии поездки в момент времени симулятора.",
                    icon: "hand.tap.fill"
                )
                FlowLayout(spacing: 8) {
                    ForEach(JourneyAction.allCases) { action in
                        Button {
                            apply(action)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: action.icon)
                                    .font(.caption.weight(.bold))
                                Text(action.title)
                                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Theme.accent.opacity(0.10), in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.2), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("simulator.action.\(action.rawValue)")
                    }
                }
                Text("Если действие неприменимо к выбранному моменту (например, отметка о пересадке для прямого маршрута), этап и отметки не изменятся.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var resetCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(
                    title: "Сброс",
                    subtitle: "Вернуть копию поездки и время к исходному состоянию.",
                    icon: "arrow.counterclockwise"
                )
                Button {
                    simTrip = originalTrip
                    simNow = Date()
                } label: {
                    Label("Сбросить симулятор", systemImage: "arrow.counterclockwise.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("simulator.reset")
            }
        }
    }

    private func apply(_ action: JourneyAction) {
        _ = JourneyEngine.apply(action, to: &simTrip, now: simNow)
    }
}

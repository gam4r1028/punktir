import SwiftUI
import CoreLocation

/// Вкладка «В пути»: текущий этап поездки с живым обратным отсчётом, ручные
/// отметки, GPS-сопоставление с маршрутом, таймлайн плеч и пересадок,
/// управление Live Activity и локальный симулятор поездки.
struct JourneyTabView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.motionSettings) private var motion

    @State private var showSimulator = false
    @State private var activeAlert: JourneyAlert?

    private enum JourneyAlert: Identifiable {
        case arriveHome
        case completeManually(tripID: UUID)

        var id: String {
            switch self {
            case .arriveHome: return "arriveHome"
            case .completeManually(let tripID): return "complete-\(tripID.uuidString)"
            }
        }
    }

    var body: some View {
        Group {
            if let trip = appState.activeTrip {
                if trip.ticketPurchased, trip.selectedRoute != nil {
                    accompaniedContent(trip)
                } else {
                    notAccompaniedContent(trip)
                }
            } else {
                noTripContent
            }
        }
        .sheet(isPresented: $showSimulator) {
            if let trip = appState.activeTrip {
                JourneySimulatorSheet(trip: trip, stations: appState.allStations)
                    .environmentObject(appState)
            }
        }
    }

    // MARK: - Accompanied trip

    private func accompaniedContent(_ trip: Trip) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TimelineView(.periodic(from: .now, by: appState.settings.effectiveUITickInterval)) { context in
                    let now = context.date
                    let phase = JourneyEngine.phase(for: trip, now: now)
                    VStack(alignment: .leading, spacing: 16) {
                        phaseHero(trip: trip, phase: phase, now: now)
                        gpsCard(trip: trip, phase: phase, now: now)
                    }
                }
                upcomingEventsSection(trip: trip)
                timelineSection(trip: trip)
                liveActivitySection(trip)
                simulatorCard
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
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .arriveHome:
                return Alert(
                    title: Text("Завершить поездку?"),
                    message: Text("Поездка перейдёт в архив, Live Activity завершится, а оставшиеся напоминания будут отменены. Расходы, подарки, сборы и дневник сохранятся."),
                    primaryButton: .destructive(Text("Я дома, завершить")) {
                        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
                        appState.applyJourneyAction(.arriveHome)
                    },
                    secondaryButton: .cancel(Text("Отмена"))
                )
            case .completeManually(let tripID):
                return Alert(
                    title: Text("Завершить поездку вручную?"),
                    message: Text("Поездка сразу перейдёт в архив, даже если по расписанию вы ещё в пути. Это действие нельзя отменить."),
                    primaryButton: .destructive(Text("Завершить")) {
                        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
                        appState.completeTripManually(tripID: tripID)
                    },
                    secondaryButton: .cancel(Text("Отмена"))
                )
            }
        }
    }

    // MARK: - Phase hero

    private func phaseHero(trip: Trip, phase: TripPhase, now: Date) -> some View {
        let route = trip.selectedRoute
        let event = JourneyEngine.nextEvent(for: trip, stations: appState.allStations, phase: phase, now: now)
        let progress = overallProgress(route: route, phase: phase, now: now)
        let action = JourneyEngine.primaryAction(for: trip, phase: phase)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: phase.icon)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(Color.white.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ТЕКУЩИЙ ЭТАП")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .tracking(1.1)
                            .foregroundStyle(.white.opacity(0.72))
                        Text(phase.title)
                            .font(.system(.title2, design: .rounded, weight: .heavy))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("journey.phaseTitle")
                    }
                }
                Spacer(minLength: 6)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(.headline, design: .rounded, weight: .heavy))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.15), in: Capsule())
            }

            Text(phase.explanatoryText)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                if let event {
                    Text("ДАЛЕЕ · \(event.title.uppercased())")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(CountdownFormat.text(until: event.date, now: now))
                            .font(.system(.title, design: .rounded, weight: .heavy))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityIdentifier("journey.countdown")
                        Text(DateFormatters.dateTime.string(from: event.date))
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                } else {
                    Text(phase == .completed ? "Поездка завершена и добавлена в архив" : "Ближайших событий по расписанию нет")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Общий прогресс поездки")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                    Spacer(minLength: 4)
                    Text(trip.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                HeroProgressBar(value: progress)
            }

            if let action {
                Button {
                    handlePrimary(action)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: action.icon)
                        Text(action.title)
                    }
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.accentDeep)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("journey.primaryAction")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        }
        .shadow(color: Theme.accent.opacity(0.25), radius: 20, y: 10)
    }

    private func handlePrimary(_ action: JourneyAction) {
        Haptics.impact(enabled: appState.settings.hapticsEnabled, style: .medium)
        if action == .arriveHome {
            activeAlert = .arriveHome
        } else {
            appState.applyJourneyAction(action)
        }
    }

    private func overallProgress(route: RouteOption?, phase: TripPhase, now: Date) -> Double {
        if phase == .completed { return 1 }
        guard let route else { return 0 }
        let start = route.outboundDeparture
        let end = route.returnArrival
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }

    // MARK: - GPS card

    private func gpsCard(trip: Trip, phase: TripPhase, now: Date) -> some View {
        let gps = appState.gpsState
        let enabled = appState.settings.gpsEnabled
        return CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "GPS и маршрут", subtitle: appState.gpsSummaryText, icon: "location.fill")

                if !enabled {
                    NoticeBanner(
                        text: "GPS выключен в настройках. Сопровождение работает по расписанию и ручным отметкам. Включите геолокацию, чтобы видеть ближайшую станцию и расстояние до следующей.",
                        icon: "location.slash.fill",
                        tint: Theme.warning
                    )
                    Button {
                        appState.settings.gpsEnabled = true
                    } label: {
                        Label("Включить GPS", systemImage: "location.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("journey.gps.enable")
                } else {
                    switch gps.authorizationStatus {
                    case .notDetermined:
                        NoticeBanner(
                            text: "Разрешите доступ к геолокации, чтобы сопоставлять ваше положение с маршрутом. Без разрешения сопровождение работает по расписанию и ручным отметкам.",
                            icon: "location.circle.fill",
                            tint: Theme.accent
                        )
                        Button {
                            appState.requestLocationPermission()
                        } label: {
                            Label("Разрешить геолокацию", systemImage: "location.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .prominentAction()
                        .accessibilityIdentifier("journey.gps.request")
                    case .denied, .restricted:
                        NoticeBanner(
                            text: "Доступ к геолокации запрещён в системных настройках. Сопровождение продолжает работать по расписанию — GPS можно включить позже.",
                            icon: "location.slash.fill",
                            tint: Theme.warning
                        )
                        Button {
                            appState.openSystemSettings()
                        } label: {
                            Label("Открыть системные настройки", systemImage: "gearshape.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .secondaryAction()
                    default:
                        authorizedGPSContent(gps: gps, trip: trip, phase: phase)
                    }
                }

                if let error = gps.errorMessage, !error.isEmpty {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("Координаты используются только на этом устройстве для сопоставления с маршрутом и никуда не отправляются. Этап поездки меняется по расписанию и вашим отметкам.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func authorizedGPSContent(gps: GPSState, trip: Trip, phase: TripPhase) -> some View {
        if let location = gps.location, gps.hasFix {
            if let match = LocationMatchingService.match(location: location, trip: trip, stations: appState.allStations, phase: phase) {
                VStack(spacing: 8) {
                    DetailRow(
                        title: "Ближайшая станция",
                        value: "\(match.nearestStationName) · \(GeoMath.formatDistance(match.nearestDistance))",
                        icon: "mappin.and.ellipse"
                    )
                    if let next = match.nextStationName, let distance = match.distanceToNextStation {
                        DetailRow(
                            title: "Следующая станция",
                            value: "\(next) · \(GeoMath.formatDistance(distance))",
                            icon: "arrow.forward.circle"
                        )
                    }
                    if let progress = match.legProgress {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Прогресс текущего плеча")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                Spacer(minLength: 4)
                                Text("\(Int((progress * 100).rounded()))%")
                                    .font(.system(.caption, design: .rounded, weight: .bold))
                                    .foregroundStyle(Theme.accent)
                                    .monospacedDigit()
                            }
                            LinearProgressBar(value: progress, tint: Theme.accent)
                        }
                    }
                    if let legIndex = match.legIndex,
                       let origin = match.legOriginStationID,
                       let destination = match.legDestinationStationID,
                       let route = trip.selectedRoute,
                       route.allSegments.indices.contains(legIndex) {
                        HStack(spacing: 8) {
                            Image(systemName: "tram.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.accent)
                            Text("Плечо: \(appState.stationName(id: origin)) → \(appState.stationName(id: destination)) · поезд №\(route.allSegments[legIndex].trainNumber)")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                    if let offLine = match.distanceFromLegLine, offLine > LocationMatchingService.offRouteThreshold {
                        NoticeBanner(
                            text: "Вы примерно в \(GeoMath.formatDistance(offLine)) от линии маршрута. Возможно, поезд идёт другим путём или вы отклонились от маршрута — ориентируйтесь на расписание и объявления.",
                            icon: "exclamationmark.triangle.fill",
                            tint: Theme.warning
                        )
                    }
                    if match.isNearNextStation, let next = match.nextStationName {
                        NoticeBanner(
                            text: "Вы рядом со станцией «\(next)». Если это следующий пункт маршрута, можно отметить событие вручную основной кнопкой выше.",
                            icon: "checkmark.circle.fill",
                            tint: Theme.positive
                        )
                    }
                    HStack(spacing: 8) {
                        if let accuracy = gps.accuracyText {
                            TagPill(text: accuracy, icon: "scope", tint: Theme.accent)
                        }
                        if let updated = gps.lastUpdate {
                            TagPill(text: "Обновлено \(DateFormatters.time.string(from: updated))", icon: "clock", tint: Theme.textSecondary)
                        }
                        if gps.isTracking {
                            TagPill(text: "Отслеживание активно", icon: "dot.radiowaves.left.and.right", tint: Theme.positive)
                        }
                    }
                }
            } else {
                Text("Маршрут не выбран — сопоставление GPS недоступно.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        } else if gps.signalLost {
            NoticeBanner(
                text: "Сигнал GPS потерян. Последняя известная позиция может быть устаревшей; этап определяется по расписанию и вашим отметкам.",
                icon: "location.slash.fill",
                tint: Theme.warning
            )
        } else {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(Theme.accent)
                Text("Ожидаем сигнал GPS…")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: - Upcoming events

    private func upcomingEventsSection(trip: Trip) -> some View {
        TimelineView(.periodic(from: .now, by: appState.settings.batterySaverEnabled ? 60 : 30)) { context in
            let now = context.date
            let phase = JourneyEngine.phase(for: trip, now: now)
            let events = upcomingEvents(for: trip, phase: phase, now: now)
            CardShell(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(
                        title: "Ближайшие события",
                        subtitle: "Время указано в часовом поясе Беларуси (Europe/Minsk)",
                        icon: "calendar.badge.clock"
                    )
                    if events.isEmpty {
                        Text(phase == .completed ? "Поездка завершена — событий больше нет." : "В расписании не осталось будущих событий.")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(Array(events.indices), id: \.self) { index in
                            let event = events[index]
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: event.icon)
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(index == 0 ? Theme.accent : Theme.textSecondary)
                                    .frame(width: 30, height: 30)
                                    .background((index == 0 ? Theme.accent : Theme.textSecondary).opacity(0.12), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.title)
                                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(event.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 6)
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(DateFormatters.time.string(from: event.date))
                                        .font(.system(.subheadline, design: .rounded, weight: .heavy))
                                        .foregroundStyle(Theme.textPrimary)
                                        .monospacedDigit()
                                    Text(DateFormatters.dayShort.string(from: event.date))
                                        .font(.caption2)
                                        .foregroundStyle(Theme.textTertiary)
                                }
                            }
                            if index < events.count - 1 {
                                HairlineDivider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func upcomingEvents(for trip: Trip, phase: TripPhase, now: Date) -> [JourneyEvent] {
        guard let route = trip.selectedRoute, phase != .completed else { return [] }
        let name: (String) -> String = { appState.stationName(id: $0) }
        let origin = name(trip.originStationID)
        let destination = name(trip.destinationStationID)
        let outbound = route.outbound
        let inbound = route.inbound
        var events: [JourneyEvent] = []
        if let first = outbound.first {
            events.append(JourneyEvent(title: "Отправление из \(origin)", subtitle: "Поезд №\(first.trainNumber)", date: first.departure, icon: "tram.fill"))
        }
        if outbound.count > 1 {
            events.append(JourneyEvent(title: "Пересадка в \(name(outbound[0].toStationID))", subtitle: "Прибытие поезда №\(outbound[0].trainNumber)", date: outbound[0].arrival, icon: "arrow.triangle.swap"))
            events.append(JourneyEvent(title: "Следующий поезд из \(name(outbound[0].toStationID))", subtitle: "№\(outbound[1].trainNumber) до \(destination)", date: outbound[1].departure, icon: "tram.fill"))
        }
        if let last = outbound.last {
            events.append(JourneyEvent(title: "Прибытие в \(destination)", subtitle: "Поезд №\(last.trainNumber)", date: last.arrival, icon: "mappin.and.ellipse"))
            events.append(JourneyEvent(title: "Можно выходить в город", subtitle: "Поездка в городе", date: last.arrival.addingTimeInterval(JourneyEngine.arrivalGrace), icon: "building.2.fill"))
        }
        if let first = inbound.first {
            events.append(JourneyEvent(title: "Пора на вокзал", subtitle: "Обратный поезд №\(first.trainNumber) в \(DateFormatters.time.string(from: first.departure))", date: first.departure.addingTimeInterval(-JourneyEngine.returnPreparationLead), icon: "clock.badge.exclamationmark.fill"))
            events.append(JourneyEvent(title: "Обратный поезд", subtitle: "№\(first.trainNumber) из \(destination)", date: first.departure, icon: "tram.fill"))
        }
        if inbound.count > 1 {
            events.append(JourneyEvent(title: "Пересадка в \(name(inbound[0].toStationID))", subtitle: "Прибытие поезда №\(inbound[0].trainNumber)", date: inbound[0].arrival, icon: "arrow.triangle.swap"))
            events.append(JourneyEvent(title: "Следующий поезд из \(name(inbound[0].toStationID))", subtitle: "№\(inbound[1].trainNumber) до \(origin)", date: inbound[1].departure, icon: "tram.fill"))
        }
        if let last = inbound.last {
            events.append(JourneyEvent(title: "Прибытие домой", subtitle: "Поезд №\(last.trainNumber)", date: last.arrival, icon: "house.fill"))
        }
        return events
            .filter { $0.date > now.addingTimeInterval(1) }
            .sorted { $0.date < $1.date }
            .prefix(5)
            .map { $0 }
    }

    // MARK: - Segment timeline

    private func timelineSection(trip: Trip) -> some View {
        TimelineView(.periodic(from: .now, by: appState.settings.batterySaverEnabled ? 60 : 30)) { context in
            let phase = JourneyEngine.phase(for: trip, now: context.date)
            let currentIndex = JourneyEngine.currentLegIndex(for: trip, phase: phase)
            CardShell(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(
                        title: "Этапы поездки",
                        subtitle: "Текущий этап: \(phase.title). Маршрут закреплён после подтверждения билетов.",
                        icon: "list.bullet.below.rectangle"
                    )
                    if let route = trip.selectedRoute {
                        segmentGroup(
                            title: "Туда",
                            icon: "arrow.up.right.circle.fill",
                            tint: Theme.accent,
                            segments: route.outbound,
                            globalOffset: 0,
                            trip: trip,
                            phase: phase,
                            currentIndex: currentIndex
                        )
                        HairlineDivider()
                            .padding(.vertical, 2)
                        segmentGroup(
                            title: "Обратно",
                            icon: "arrow.down.left.circle.fill",
                            tint: Theme.violet,
                            segments: route.inbound,
                            globalOffset: route.outbound.count,
                            trip: trip,
                            phase: phase,
                            currentIndex: currentIndex
                        )
                        if phase != .completed {
                            Button(role: .destructive) {
                                activeAlert = .completeManually(tripID: trip.id)
                            } label: {
                                Label("Завершить поездку вручную", systemImage: "flag.checkered")
                                    .frame(maxWidth: .infinity)
                            }
                            .secondaryAction()
                            .accessibilityIdentifier("journey.completeManually")
                        }
                    }
                }
            }
        }
    }

    private func segmentGroup(
        title: String,
        icon: String,
        tint: Color,
        segments: [TrainSegment],
        globalOffset: Int,
        trip: Trip,
        phase: TripPhase,
        currentIndex: Int?
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .heavy))
                    .foregroundStyle(tint)
                Spacer(minLength: 4)
                Text("\(DateFormatters.dayShort.string(from: segments.first?.departure ?? trip.outboundDate))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(Array(segments.indices), id: \.self) { index in
                let globalIndex = globalOffset + index
                segmentRow(
                    segment: segments[index],
                    index: globalIndex,
                    phase: phase,
                    currentIndex: currentIndex
                )
                if index < segments.count - 1 {
                    transferRow(
                        first: segments[index],
                        second: segments[index + 1],
                        minimumMinutes: trip.minimumTransferMinutes
                    )
                }
            }
        }
    }

    private func segmentRow(segment: TrainSegment, index: Int, phase: TripPhase, currentIndex: Int?) -> some View {
        let isPast: Bool
        let isCurrent: Bool
        if phase == .completed {
            isPast = true
            isCurrent = false
        } else if let currentIndex {
            isPast = index < currentIndex
            isCurrent = index == currentIndex
        } else {
            isPast = false
            isCurrent = false
        }
        let markerTint: Color = isPast ? Theme.positive : (isCurrent ? Theme.accent : Theme.textTertiary)
        let stateText: String
        if isPast {
            stateText = "Пройдено"
        } else if isCurrent && phase.isTravel {
            stateText = "Сейчас"
        } else if isCurrent {
            stateText = "Следующий"
        } else {
            stateText = "Впереди"
        }
        let fromName = appState.stationName(id: segment.fromStationID)
        let toName = appState.stationName(id: segment.toStationID)
        let dayShift = Int(BelarusTime.startOfDay(segment.arrival).timeIntervalSince(BelarusTime.startOfDay(segment.departure)) / 86_400)
        return HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill(markerTint.opacity(0.16))
                if isPast {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(markerTint)
                } else {
                    Text("\(index + 1)")
                        .font(.system(.caption, design: .rounded, weight: .heavy))
                        .foregroundStyle(markerTint)
                        .monospacedDigit()
                }
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Поезд №\(segment.trainNumber)")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(isPast ? Theme.textSecondary : Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if isCurrent {
                        TagPill(text: stateText, icon: phase.isTravel ? "dot.radiowaves.left.and.right" : "arrow.forward", tint: Theme.accent, filled: true)
                    } else if isPast {
                        TagPill(text: stateText, icon: "checkmark", tint: Theme.positive)
                    }
                    Spacer(minLength: 4)
                    Text("\(DateFormatters.time.string(from: segment.departure)) → \(DateFormatters.time.string(from: segment.arrival))\(dayShift > 0 ? " (+\(dayShift) дн.)" : "")")
                        .font(.system(.subheadline, design: .rounded, weight: .heavy))
                        .foregroundStyle(isPast ? Theme.textSecondary : Theme.textPrimary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Text("\(fromName) → \(toName)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(segment.trainType.shortTitle) · в пути \(DurationFormat.short(minutes: segment.durationMinutes))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((isCurrent ? Theme.accent : Theme.surfaceMuted).opacity(isCurrent ? 0.10 : 0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func transferRow(first: TrainSegment, second: TrainSegment, minimumMinutes: Int) -> some View {
        let hubName = appState.stationName(id: first.toStationID)
        let layover = RouteOption.minutes(from: first.arrival, to: second.departure)
        let isTight = layover < minimumMinutes
        let tint: Color = isTight ? Theme.warning : Theme.violet
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "arrow.triangle.swap")
                .font(.footnote.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.13), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text("Пересадка в \(hubName) · \(DurationFormat.short(minutes: max(0, layover)))")
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Прибытие \(DateFormatters.time.string(from: first.arrival)) → отправление \(DateFormatters.time.string(from: second.departure)). \(isTight ? "Запас меньше выбранного минимума (\(minimumMinutes) мин) — будьте внимательны." : "Запас пересадки не меньше выбранного минимума (\(minimumMinutes) мин).")")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Live Activity

    private func liveActivitySection(_ trip: Trip) -> some View {
        TimelineView(.periodic(from: .now, by: appState.settings.effectiveUITickInterval)) { context in
            let now = context.date
            let phase = JourneyEngine.phase(for: trip, now: now)
            let content = TripActivityContentBuilder.content(
                for: trip,
                stations: appState.allStations,
                phase: phase,
                now: now,
                gpsText: appState.gpsSummaryText
            )
            let status = appState.liveActivityStatus
            CardShell(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Live Activity", subtitle: status.title, icon: "rectangle.topthird.inset.filled")
                    HStack(spacing: 8) {
                        Circle()
                            .fill(liveActivityTint(status))
                            .frame(width: 10, height: 10)
                        Text(status.title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                    }
                    if let message = appState.liveActivityMessage, !message.isEmpty {
                        NoticeBanner(text: message, icon: "info.circle.fill", tint: Theme.warning)
                    }
                    LockScreenPreview(content: content, tripTitle: trip.title, now: now)
                    if status != .active {
                        NoticeBanner(
                            text: "Сейчас Live Activity не показывается на экране блокировки. Предпросмотр выше построен из тех же данных, что использует расширение.",
                            icon: "info.circle.fill",
                            tint: Theme.textSecondary
                        )
                    }
                    Button {
                        Task { await appState.syncLiveActivity() }
                    } label: {
                        Label("Обновить Live Activity", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("journey.liveActivity.sync")
                    Text("Экран блокировки и Dynamic Island показывают тот же этап, что и приложение. Live Activity запускается для активной поездки с подтверждёнными билетами; на симуляторе она может быть недоступна — статус всегда честный.")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func liveActivityTint(_ status: LiveActivityStatus) -> Color {
        switch status {
        case .active: return Theme.positive
        case .disabled, .unavailable: return Theme.warning
        case .error: return Theme.danger
        case .inactive: return Theme.textTertiary
        }
    }

    // MARK: - Simulator trigger

    private var simulatorCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(
                    title: "Симулятор поездки",
                    subtitle: "Посмотрите, как меняются этап, обратный отсчёт и Live Activity, не дожидаясь реальных дат.",
                    icon: "play.circle.fill"
                )
                Button {
                    showSimulator = true
                } label: {
                    Label("Открыть симулятор", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .prominentAction()
                .accessibilityIdentifier("journey.simulator")
                Text("Симулятор работает только с локальной копией поездки: ваши отметки, бюджет, уведомления и настоящая Live Activity не изменяются.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Not accompanied states

    private func notAccompaniedContent(_ trip: Trip) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: trip.phase.icon)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(Color.white.opacity(0.16), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("СОПРОВОЖДЕНИЕ ПОЕЗДКИ")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .tracking(1.1)
                                .foregroundStyle(.white.opacity(0.72))
                            Text(trip.phase.title)
                                .font(.system(.title2, design: .rounded, weight: .heavy))
                                .foregroundStyle(.white)
                        }
                    }
                    Text(trip.title)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                    Text(trip.phase.explanatoryText)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.84))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                }

                CardShell(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(
                            title: trip.selectedRoute == nil ? "Сначала выберите маршрут" : "Подтвердите покупку билетов",
                            subtitle: trip.selectedRoute == nil
                                ? "Сопровождение, GPS-сопоставление, напоминания и Live Activity включаются после выбора маршрута и подтверждения билетов."
                                : "Маршрут выбран. Когда билеты будут у вас на руках, подтвердите покупку — приложение учтёт расход, настроит напоминания и запустит Live Activity.",
                            icon: "tram.fill"
                        )
                        VStack(alignment: .leading, spacing: 8) {
                            stepRow(number: 1, title: "Выберите маршрут туда и обратно", done: trip.selectedRoute != nil)
                            stepRow(number: 2, title: "Подтвердите покупку билетов", done: trip.ticketPurchased)
                            stepRow(number: 3, title: "Сопровождение, GPS, напоминания и Live Activity", done: false)
                        }
                        Button {
                            appState.selectedTab = .route
                        } label: {
                            Label(trip.selectedRoute == nil ? "К выбору маршрута" : "К подтверждению билетов", systemImage: "arrow.right.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .prominentAction()
                        .accessibilityIdentifier("journey.goToRoute")
                    }
                }

                CardShell(padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "Что появится здесь", icon: "sparkles")
                        featureRow(icon: "clock.fill", title: "Живой обратный отсчёт", text: "До отправления, пересадки, возвращения на вокзал и прибытия домой.")
                        featureRow(icon: "location.fill", title: "GPS-сопоставление", text: "Ближайшая станция, следующая станция и расстояние до неё — без отправки координат в сеть.")
                        featureRow(icon: "rectangle.topthird.inset.filled", title: "Live Activity", text: "Текущий этап и обратный отсчёт на экране блокировки и в Dynamic Island.")
                        featureRow(icon: "checklist", title: "Ручные отметки", text: "Если событие произошло раньше или позже расписания, отметьте его одной кнопкой.")
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 28)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private func stepRow(number: Int, title: String, done: Bool) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill((done ? Theme.positive : Theme.textTertiary).opacity(0.15))
                if done {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Theme.positive)
                } else {
                    Text("\(number)")
                        .font(.system(.caption, design: .rounded, weight: .heavy))
                        .foregroundStyle(Theme.textTertiary)
                        .monospacedDigit()
                }
            }
            .frame(width: 28, height: 28)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(done ? Theme.textSecondary : Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func featureRow(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            IconBadge(systemName: icon, tint: Theme.accent, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(text)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var noTripContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                EmptyStateCard(
                    icon: "tram.fill",
                    title: "Нет активной поездки",
                    message: "Создайте поездку и выберите маршрут — здесь появится сопровождение с обратным отсчётом, GPS, этапами и Live Activity.",
                    actionTitle: "Перейти к маршруту",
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
}

// MARK: - Hero progress

private struct HeroProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22))
                Capsule()
                    .fill(Color.white)
                    .frame(width: max(0, min(1, value)) * proxy.size.width)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

// MARK: - Lock screen preview

/// Предпросмотр карточки Live Activity в стиле экрана блокировки. Строится из
/// того же `ContentState`, что получает расширение виджета.
struct LockScreenPreview: View {
    let content: TripActivityAttributes.ContentState
    let tripTitle: String
    let now: Date

    private var tint: Color {
        switch content.tone {
        case .neutral: return Color.white.opacity(0.88)
        case .accent: return Color(red: 0.42, green: 0.68, blue: 1.0)
        case .violet: return Color(red: 0.74, green: 0.61, blue: 1.0)
        case .warning: return Color(red: 1.0, green: 0.72, blue: 0.36)
        case .positive: return Color(red: 0.34, green: 0.90, blue: 0.68)
        }
    }

    private var headline: String {
        content.headline.isEmpty ? content.phaseTitle : content.headline
    }

    private var detail: String {
        content.detailLine.isEmpty ? content.nextStopName : content.detailLine
    }

    private var countdownCaption: String {
        switch content.style {
        case .preparation, .departureSoon, .stationWarning:
            return "до отправления"
        case .transfer:
            return "до следующего поезда"
        case .city:
            return content.headline == "Прибытие" ? "до выхода в город" : "до вокзала"
        case .idle, .transit, .completed:
            return ""
        }
    }

    private var isCountdownStyle: Bool {
        switch content.style {
        case .preparation, .departureSoon, .stationWarning, .transfer, .city:
            return true
        case .idle, .transit, .completed:
            return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            mainContent
            footer
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color(red: 0.055, green: 0.090, blue: 0.200), Color(red: 0.070, green: 0.200, blue: 0.420)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Предпросмотр Live Activity. \(headline). \(detail). \(isCountdownStyle ? countdownCaption : content.routeSummary).")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: content.phaseSymbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(tint.opacity(0.18), in: Circle())
            Text("ПУНКТИР")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.9))
            Text(tripTitle)
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(content.isLiveData ? "Расписание: live" : "Расписание: снимок или кэш")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        switch content.style {
        case .transit:
            transitContent
        case .completed, .idle:
            statusContent
        case .preparation, .departureSoon, .stationWarning, .transfer, .city:
            countdownContent
        }
    }

    private var countdownContent: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headline)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(tint)
                    .fixedSize(horizontal: false, vertical: true)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(countdownCaption)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.70))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let timer = content.timerDate, timer > now {
                    Text(CountdownFormat.text(until: timer, now: now))
                        .font(.system(.title2, design: .rounded, weight: .heavy))
                        .foregroundStyle(tint)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                } else {
                    Text(content.timerDate == nil ? "—" : "00:00")
                        .font(.system(.title2, design: .rounded, weight: .heavy))
                        .foregroundStyle(tint.opacity(0.85))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                if let timer = content.timerDate {
                    Text("в \(DateFormatters.time.string(from: timer))")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.68))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: 150, alignment: .trailing)
        }
    }

    private var transitContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(headline)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                Spacer(minLength: 4)
                if let arrival = content.lineEndDate ?? content.timerDate {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("прибытие")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.68))
                        Text(DateFormatters.time.string(from: arrival))
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                            .foregroundStyle(tint)
                            .monospacedDigit()
                    }
                }
            }
            if !content.lineStartName.isEmpty, !content.lineEndName.isEmpty {
                PreviewTransitLine(
                    startName: content.lineStartName,
                    endName: content.lineEndName,
                    startDate: content.lineStartDate,
                    endDate: content.lineEndDate,
                    progress: content.lineProgress,
                    tint: tint
                )
            } else {
                PreviewProgressBar(value: content.progress)
            }
        }
    }

    private var statusContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(headline)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Label(content.gpsStateText, systemImage: "location.fill")
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            Text("обновлено \(DateFormatters.time.string(from: content.updatedAt))")
                .monospacedDigit()
                .lineLimit(1)
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .foregroundStyle(.white.opacity(0.68))
    }
}

/// Линия пути в предпросмотре: станции, время и точка текущей позиции.
private struct PreviewTransitLine: View {
    let startName: String
    let endName: String
    let startDate: Date?
    let endDate: Date?
    let progress: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                let usable = max(0, proxy.size.width - 10)
                let clamped = min(1, max(0, progress))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: 4)
                    Capsule()
                        .fill(tint)
                        .frame(width: max(4, usable * clamped), height: 4)
                    Circle()
                        .fill(tint)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 1))
                        .offset(x: usable * clamped)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 12)

            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(startName)
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if let startDate {
                        Text(DateFormatters.time.string(from: startDate))
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.62))
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(endName)
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if let endDate {
                        Text(DateFormatters.time.string(from: endDate))
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(tint)
                            .monospacedDigit()
                    }
                }
            }
        }
    }
}

private struct PreviewProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.2))
                Capsule()
                    .fill(Color.white.opacity(0.92))
                    .frame(width: max(0, min(1, value)) * proxy.size.width)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

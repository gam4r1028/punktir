import SwiftUI

/// Первый экран: направление, даты и поезд. Тарифы и настройки — в деталях.
struct RouteTabView: View {
    @EnvironmentObject private var appState: AppState
    @State private var filters = RouteFilterState()
    @State private var visibleCount = 20
    @State private var showFilters = false
    @State private var showSettings = false
    @State private var showSwitcher = false
    @State private var editorTarget: TripEditorTarget?
    @State private var detailOption: RouteOption?
    @State private var ticketOption: RouteOption?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let trip = appState.activeTrip {
                        searchCard(trip)
                        if let route = trip.selectedRoute {
                            selectedCard(trip, route)
                        }
                        results(trip)
                    } else {
                        ContentUnavailableView {
                            Label("Куда поедем?", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        } description: {
                            Text("Выберите станции и день поездки.")
                        } actions: {
                            Button("Новая поездка") { editorTarget = TripEditorTarget(trip: nil) }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(AppBackground())
            .navigationTitle("Маршрут")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSwitcher = true } label: { Image(systemName: "rectangle.stack") }
                        .accessibilityLabel("Мои поездки")
                        .accessibilityIdentifier("route.tripSwitcher")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { editorTarget = TripEditorTarget(trip: nil) } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Новая поездка")
                        .accessibilityIdentifier("route.newTrip")
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Настройки")
                        .accessibilityIdentifier("route.openSettings")
                }
            }
            .refreshable { await appState.refreshActiveSchedule() }
        }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(appState) }
        .sheet(isPresented: $showSwitcher) { TripSwitcherSheet().environmentObject(appState) }
        .sheet(isPresented: $showFilters) {
            RouteFiltersSheet(filters: $filters, budget: appState.activeTrip?.budgetTotal ?? 300,
                              minimumTransferMinutes: appState.activeTrip?.minimumTransferMinutes ?? 20)
        }
        .sheet(item: $editorTarget) { target in
            TripEditorSheet(trip: target.trip, settings: appState.settings).environmentObject(appState)
        }
        .sheet(item: $detailOption) { RouteDetailSheet(option: $0).environmentObject(appState) }
        .sheet(item: $ticketOption) { TicketConfirmSheet(option: $0).environmentObject(appState) }
        .onChange(of: appState.activeTripID) { _, _ in
            filters = RouteFilterState()
            visibleCount = 20
        }
    }

    private func searchCard(_ trip: Trip) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Button { editorTarget = TripEditorTarget(trip: trip) } label: {
                HStack(spacing: 16) {
                    VStack(spacing: 5) {
                        Circle().strokeBorder(Theme.accent, lineWidth: 2).frame(width: 10, height: 10)
                        Rectangle().fill(Theme.strokeStrong).frame(width: 1, height: 27)
                        Circle().fill(Theme.accent).frame(width: 10, height: 10)
                    }.accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 22) {
                        Text(appState.stationName(id: trip.originStationID))
                        Text(appState.stationName(id: trip.destinationStationID))
                    }
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("route.tripTitle")
                    Spacer(minLength: 0)
                    Image(systemName: "pencil").foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("route.editTrip")
            Divider()
            Button { editorTarget = TripEditorTarget(trip: trip) } label: {
                HStack {
                    Label(DateFormatters.dayWithWeekday.string(from: trip.outboundDate), systemImage: "calendar")
                    Spacer(minLength: 6)
                    Text(BelarusTime.sameDay(trip.outboundDate, trip.returnDate)
                         ? "Туда и обратно" : "Назад \(DateFormatters.dayShort.string(from: trip.returnDate))")
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
            }
            .buttonStyle(.plain)
            Button {
                Task { await appState.refreshActiveSchedule() }
            } label: {
                HStack(spacing: 10) {
                    if appState.isRefreshingSchedule { ProgressView().tint(.white) }
                    Text(appState.isRefreshingSchedule ? "Ищем поезда…" : "Найти поезда")
                }.frame(maxWidth: .infinity)
            }
            .prominentAction()
            .disabled(appState.isRefreshingSchedule)
            .accessibilityIdentifier("route.refresh")
            if let error = appState.scheduleRefreshError {
                Text(error).font(.footnote).foregroundStyle(Theme.warning)
                Link("Открыть БЖД", destination: sourceURL(trip)).font(.footnote.weight(.medium))
            }
        }
        .padding(22)
        .background(Theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 28))
    }

    private func selectedCard(_ trip: Trip, _ route: RouteOption) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(trip.ticketPurchased ? "Всё готово к поездке" : "Ваш маршрут", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.positive)
                Spacer()
                Button("Подробнее") { detailOption = route }.font(.subheadline)
            }.font(.subheadline.weight(.semibold))
            Text("\(DateFormatters.time.string(from: route.outboundDeparture)) — \(DateFormatters.time.string(from: route.returnArrival))")
                .font(.system(.title, design: .rounded, weight: .semibold)).monospacedDigit()
            if let warning = trip.scheduleWarning {
                Text(warning).font(.footnote).foregroundStyle(Theme.warning)
            }
            if trip.ticketPurchased {
                Button { appState.selectedTab = .journey } label: {
                    Label("Открыть сопровождение", systemImage: "arrow.right")
                        .frame(maxWidth: .infinity)
                }.secondaryAction()
            } else {
                Button("Билеты куплены") { ticketOption = route }
                    .prominentAction()
                    .accessibilityIdentifier("route.active.confirmTickets")
            }
        }
        .padding(20)
        .background(Theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 26))
    }

    private func results(_ trip: Trip) -> some View {
        let query = filters.makeQuery(for: trip)
        let found = RouteSearchService.search(snapshot: appState.schedule, query: query)
        let options = RouteSearchService.sorted(found.options, by: filters.sort, minTransferMinutes: query.minTransferMinutes)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Варианты поездки").font(.title3.weight(.semibold))
                Spacer()
                Button { showFilters = true } label: { Image(systemName: "slider.horizontal.3") }
                    .accessibilityLabel("Фильтры")
                    .accessibilityIdentifier("route.filters")
            }
            HStack(spacing: 8) {
                ForEach([RouteSort.recommended, .fastest, .cheapest], id: \.self) { sort in
                    FilterChip(title: shortTitle(sort), isSelected: filters.sort == sort) { filters.sort = sort }
                }
            }
            if options.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(appState.isRefreshingSchedule ? "Проверяем расписание БЖД" : "Пока нет подходящих вариантов")
                        .font(.headline)
                    Text("Нажмите «Найти поезда» или измените даты и фильтры.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 24)
            } else {
                Text(options.first?.dataStatus == .live ? "С БЖД · \(DateFormatters.time.string(from: appState.schedule.fetchedAt))"
                     : "Сохранённое расписание · проверьте обновления")
                    .font(.caption).foregroundStyle(.secondary)
                LazyVStack(spacing: 12) {
                    ForEach(Array(options.prefix(visibleCount))) { option in
                        Button { detailOption = option } label: { optionCard(option) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("route.option.\(option.id)")
                    }
                    if options.count > visibleCount {
                        Button("Показать ещё") { visibleCount += 20 }.padding()
                    }
                }
            }
            departures(trip)
        }
    }

    private func departures(_ trip: Trip) -> some View {
        let rows = appState.schedule.segments.filter {
            $0.fromStationID == trip.originStationID && $0.toStationID == trip.destinationStationID
                && $0.dayKey == BelarusTime.dayKey(trip.outboundDate)
        }.sorted { $0.departure < $1.departure }
        return Group {
            if !rows.isEmpty {
                DisclosureGroup("Все прямые поезда туда · \(rows.count)") {
                    VStack(spacing: 16) {
                        ForEach(rows) { segment in
                            VStack(alignment: .leading, spacing: 6) {
                                SegmentCompactRow(segment: segment, stations: appState.allStations)
                                Text(segment.availabilitySummary).font(.caption).foregroundStyle(.secondary)
                                ForEach(segment.fares) { fare in
                                    if let price = fare.price {
                                        Text("\(fare.name) · \(Money.format(price, currency: false)) \(fare.currency) · \(fare.seatsDescription)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }.padding(.top, 14)
                }.font(.subheadline)
            }
        }
    }

    private func optionCard(_ option: RouteOption) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            legRow("Туда", departure: option.outboundDeparture, arrival: option.outboundArrival,
                   legs: option.outbound)
            Divider()
            legRow("Обратно", departure: option.returnDeparture, arrival: option.returnArrival,
                   legs: option.inbound)
            HStack {
                Label("\(DurationFormat.short(minutes: option.cityStayMinutes)) в городе", systemImage: "sun.max")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(option.pricedTotal.map { Money.format($0) } ?? "Цена на БЖД")
                    .font(.headline).foregroundStyle(Theme.textPrimary)
            }
        }
        .padding(20)
        .background(Theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 24))
    }

    private func legRow(_ title: String, departure: Date, arrival: Date, legs: [TrainSegment]) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text("\(DateFormatters.time.string(from: departure)) — \(DateFormatters.time.string(from: arrival))")
                    .font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                if !BelarusTime.sameDay(departure, arrival) {
                    Text("Прибытие \(DateFormatters.dayShort.string(from: arrival))")
                        .font(.caption).foregroundStyle(Theme.warning)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text(DurationFormat.short(minutes: Int(arrival.timeIntervalSince(departure) / 60)))
                Text(legs.count == 1 ? "Прямой" : "Через \(appState.stationName(id: legs[0].toStationID))")
            }.font(.caption).foregroundStyle(.secondary)
        }
    }

    private func shortTitle(_ sort: RouteSort) -> String {
        switch sort {
        case .recommended: return "Удобные"
        case .fastest: return "Быстрые"
        default: return "Дешевле"
        }
    }

    private func sourceURL(_ trip: Trip) -> URL {
        guard let from = appState.station(id: trip.originStationID),
              let to = appState.station(id: trip.destinationStationID),
              let url = BelZhDService.routeURL(from: from, to: to, dayKey: BelarusTime.dayKey(trip.outboundDate)) else {
            return URL(string: "https://pass.rw.by/ru/")!
        }
        return url
    }
}

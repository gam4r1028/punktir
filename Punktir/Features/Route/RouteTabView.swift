import SwiftUI

/// Вкладка «Маршрут»: активная поездка, статус расписания, выбранный маршрут,
/// быстрые и расширенные фильтры, список вариантов «туда и обратно» и переходы
/// к выбору, подтверждению покупки билетов и замене маршрута.
struct RouteTabView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.motionSettings) private var motion

    @State private var filters = RouteFilterState()
    @State private var visibleCount = 40
    @State private var showFilters = false
    @State private var showSwitcher = false
    @State private var showSettings = false
    @State private var activeAlert: RouteAlert?
    @State private var detailOption: RouteOption?
    @State private var ticketOption: RouteOption?
    @State private var editorTarget: TripEditorTarget?

    private let pageSize = 40

    private enum RouteAlert: Identifiable {
        case revertTicket(tripID: UUID, amount: Double)
        case cancelRoute(tripID: UUID, ticketPurchased: Bool, amount: Double)

        var id: String {
            switch self {
            case .revertTicket(let tripID, _): return "revert-\(tripID.uuidString)"
            case .cancelRoute(let tripID, _, _): return "cancel-\(tripID.uuidString)"
            }
        }
    }

    var body: some View {
        Group {
            if let trip = appState.activeTrip {
                content(for: trip)
            } else {
                emptyTrips
            }
        }
        .sheet(isPresented: $showFilters) {
            RouteFiltersSheet(
                filters: $filters,
                budget: appState.activeTrip?.budgetTotal ?? appState.settings.defaultBudget,
                minimumTransferMinutes: appState.activeTrip?.minimumTransferMinutes ?? appState.settings.minimumTransferMinutes
            )
        }
        .sheet(isPresented: $showSwitcher) {
            TripSwitcherSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(appState)
        }
        .sheet(item: $detailOption) { option in
            RouteDetailSheet(option: option)
                .environmentObject(appState)
        }
        .sheet(item: $ticketOption) { option in
            TicketConfirmSheet(option: option)
                .environmentObject(appState)
        }
        .sheet(item: $editorTarget) { target in
            TripEditorSheet(trip: target.trip, settings: appState.settings)
                .environmentObject(appState)
        }
        .onChange(of: appState.activeTripID) { _, _ in
            filters = RouteFilterState()
            visibleCount = pageSize
        }
    }

    // MARK: - Content

    private func content(for trip: Trip) -> some View {
        let query = filters.makeQuery(for: trip)
        let rawResult = RouteSearchService.search(snapshot: appState.schedule, query: query)
        let options = RouteSearchService.sorted(
            rawResult.options,
            by: filters.sort,
            minTransferMinutes: query.minTransferMinutes
        )
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heroCard(trip)
                if let message = appState.storageErrorMessage {
                    NoticeBanner(text: message, icon: "externaldrive.badge.exclamationmark", tint: Theme.danger)
                }
                scheduleCard
                if let route = trip.selectedRoute {
                    activeRouteCard(trip: trip, route: route)
                }
                resultsSection(
                    trip: trip,
                    options: options,
                    notes: rawResult.notes,
                    totalLegs: rawResult.outboundLegsCount + rawResult.inboundLegsCount
                )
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

    // MARK: - Hero

    private func heroCard(_ trip: Trip) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("АКТИВНАЯ ПОЕЗДКА")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.72))
                    Text(trip.title)
                        .font(.system(.title2, design: .rounded, weight: .heavy))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("route.tripTitle")
                }
                Spacer(minLength: 6)
                heroIconButton("rectangle.stack.fill", label: "Переключить поездку", identifier: "route.tripSwitcher") {
                    showSwitcher = true
                }
                heroIconButton("gearshape.fill", label: "Настройки", identifier: "route.openSettings") {
                    showSettings = true
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                    .font(.footnote.weight(.bold))
                Text("\(appState.stationName(id: trip.originStationID)) → \(appState.stationName(id: trip.destinationStationID))")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    heroPill(icon: "calendar", text: "Туда · \(DateFormatters.dayWithWeekday.string(from: trip.outboundDate))")
                    heroPill(icon: "calendar.badge.clock", text: "Обратно · \(DateFormatters.dayWithWeekday.string(from: trip.returnDate))")
                }
                VStack(alignment: .leading, spacing: 6) {
                    heroPill(icon: "calendar", text: "Туда · \(DateFormatters.dayWithWeekday.string(from: trip.outboundDate))")
                    heroPill(icon: "calendar.badge.clock", text: "Обратно · \(DateFormatters.dayWithWeekday.string(from: trip.returnDate))")
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    heroPill(icon: trip.phase.icon, text: trip.phase.title)
                    heroPill(icon: "banknote.fill", text: Money.format(trip.budgetTotal))
                }
                VStack(alignment: .leading, spacing: 6) {
                    heroPill(icon: trip.phase.icon, text: trip.phase.title)
                    heroPill(icon: "banknote.fill", text: Money.format(trip.budgetTotal))
                }
            }

            HairlineDivider()
                .background(Color.white.opacity(0.18))

            HStack(spacing: 8) {
                heroActionButton("plus.circle.fill", title: "Новая поездка", identifier: "route.newTrip") {
                    editorTarget = TripEditorTarget(trip: nil)
                }
                heroActionButton(
                    trip.isEditablePlanning ? "pencil.circle.fill" : "lock.circle.fill",
                    title: "Параметры",
                    identifier: "route.editTrip"
                ) {
                    editorTarget = TripEditorTarget(trip: trip)
                }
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

    private func heroPill(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
            Text(text)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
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

    private func heroActionButton(_ icon: String, title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.footnote.weight(.bold))
                Text(title)
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 8)
            .background(Color.white.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Schedule status

    private var scheduleCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Расписание")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(appState.schedule.source)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 4)
                    DataStatusBadge(status: appState.schedule.status, compact: true)
                }

                Text(appState.schedule.note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 8) {
                    DetailRow(title: "Получено", value: DateFormatters.full.string(from: appState.schedule.fetchedAt), icon: "clock")
                    DetailRow(title: "Сегментов в снимке", value: "\(appState.schedule.segments.count)", icon: "list.bullet")
                    DetailRow(title: "Дни", value: appState.schedule.coveredDays.joined(separator: ", "), icon: "calendar")
                }

                if appState.isRefreshingSchedule {
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(Theme.accent)
                        Text("Открываем pass.rw.by и читаем готовое расписание…")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityIdentifier("route.refreshProgress")
                }

                if !appState.settings.onlineRefreshEnabled || appState.settings.cacheOnly {
                    NoticeBanner(
                        text: appState.settings.cacheOnly
                            ? "Включён режим «только кэш»: онлайн-обновление не запускается, используется сохранённый снимок."
                            : "Онлайн-обновление выключено в настройках. Можно включить его, чтобы загружать актуальные страницы pass.rw.by.",
                        icon: "wifi.slash",
                        tint: Theme.warning,
                        actionTitle: "Открыть настройки",
                        action: { showSettings = true }
                    )
                }

                if let banner = appState.refreshBanner {
                    NoticeBanner(text: banner, icon: "checkmark.circle.fill", tint: Theme.positive)
                }
                if let error = appState.scheduleRefreshError {
                    NoticeBanner(text: error, icon: "exclamationmark.triangle.fill", tint: Theme.danger)
                }

                HStack(spacing: 10) {
                    Button {
                        Haptics.impact(enabled: appState.settings.hapticsEnabled, style: .light)
                        Task { await appState.refreshActiveSchedule(userInitiated: true) }
                    } label: {
                        HStack(spacing: 8) {
                            if appState.isRefreshingSchedule {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text(appState.isRefreshingSchedule ? "Обновляем…" : "Обновить расписание")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .disabled(appState.isRefreshingSchedule)
                    .accessibilityIdentifier("route.refresh")

                    if let url = URL(string: appState.schedule.sourceURL.isEmpty ? "https://pass.rw.by/" : appState.schedule.sourceURL) {
                        Link(destination: url) {
                            Image(systemName: "safari.fill")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 52, height: 52)
                                .glassSurface(in: Circle(), interactive: true)
                        }
                        .accessibilityLabel("Открыть pass.rw.by в браузере")
                    }
                }

                Text("Кнопка открывает официальные страницы pass.rw.by во встроенном браузерном загрузчике и читает уже отрисованное расписание. Если сайт покажет проверку браузера или CAPTCHA, приложение честно сообщит об этом и сохранит прежний снимок — токены не подделываются.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Active route

    private func activeRouteCard(trip: Trip, route: RouteOption) -> some View {
        let canRevert = trip.ticketPurchased && trip.phase == .preparation && Date() < route.outboundDeparture
        let canCancel = !trip.isCompleted && (trip.isEditablePlanning || canRevert)
        return CardShell(padding: 16, tint: trip.ticketPurchased ? Theme.positive.opacity(0.55) : Theme.accent.opacity(0.5)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(trip.ticketPurchased ? "Билеты подтверждены" : "Маршрут выбран")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(trip.ticketPurchased
                             ? "Билеты учтены в бюджете, напоминания и Live Activity настроены по маршруту."
                             : "Выбор ещё не покупка. Подтвердите билеты, когда они будут у вас на руках.")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    TagPill(
                        text: trip.ticketPurchased ? "В бюджете" : "Выбран",
                        icon: trip.ticketPurchased ? "checkmark.seal.fill" : "checkmark.circle.fill",
                        tint: trip.ticketPurchased ? Theme.positive : Theme.accent,
                        filled: true
                    )
                }

                VStack(spacing: 8) {
                    directionLine(title: "Туда", tint: Theme.accent, segments: route.outbound)
                    HairlineDivider()
                    directionLine(title: "Обратно", tint: Theme.violet, segments: route.inbound)
                }
                .padding(12)
                .background(Theme.surfaceMuted.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                if trip.ticketPurchased {
                    VStack(spacing: 8) {
                        DetailRow(title: "Билеты в бюджете", value: Money.format(trip.ticketAmount), icon: "ticket.fill")
                        if let purchasedAt = trip.ticketsPurchasedAt {
                            DetailRow(title: "Подтверждено", value: DateFormatters.dateTime.string(from: purchasedAt), icon: "clock")
                        }
                        if let scheduled = route.pricedTotal, abs(scheduled - trip.ticketAmount) >= 0.005 {
                            DetailRow(title: "Отклонение от расписания", value: Money.signed(trip.ticketAmount - scheduled), icon: "info.circle")
                        }
                    }
                    Button {
                        Haptics.selection(enabled: appState.settings.hapticsEnabled)
                        appState.selectedTab = .journey
                    } label: {
                        Label("Открыть сопровождение", systemImage: "tram.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("route.active.openJourney")

                    HStack(spacing: 10) {
                        Button {
                            detailOption = route
                        } label: {
                            Label("Подробнее", systemImage: "doc.text.magnifyingglass")
                                .frame(maxWidth: .infinity)
                        }
                        .secondaryAction()
                        if canRevert {
                            Button(role: .destructive) {
                                activeAlert = .revertTicket(tripID: trip.id, amount: trip.ticketAmount)
                            } label: {
                                Label("Отменить покупку", systemImage: "arrow.uturn.backward")
                                    .frame(maxWidth: .infinity)
                            }
                            .secondaryAction()
                            .accessibilityIdentifier("route.active.revert")
                        }
                    }

                    if canCancel {
                        cancelRouteButton(trip: trip)
                    }
                } else {
                    Button {
                        ticketOption = route
                    } label: {
                        Label("Я купил билеты", systemImage: "ticket.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("route.active.confirmTickets")

                    Button {
                        detailOption = route
                    } label: {
                        Label("Подробнее о маршруте", systemImage: "doc.text.magnifyingglass")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()

                    if canCancel {
                        cancelRouteButton(trip: trip)
                    }
                }
            }
        }
        .accessibilityIdentifier("route.active.card")
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .revertTicket(let tripID, let amount):
                return Alert(
                    title: Text("Отменить подтверждение билетов?"),
                    message: Text("Расход на билеты \(Money.format(amount)) будет удалён из бюджета, напоминания и Live Activity отключатся. Сам маршрут останется выбранным."),
                    primaryButton: .destructive(Text("Отменить покупку")) {
                        _ = appState.revertTicketPurchase(tripID: tripID)
                    },
                    secondaryButton: .cancel(Text("Отмена"))
                )
            case .cancelRoute(let tripID, let ticketPurchased, let amount):
                return Alert(
                    title: Text(ticketPurchased ? "Отменить маршрут и покупку билетов?" : "Отменить выбранный маршрут?"),
                    message: Text(ticketPurchased
                        ? "Маршрут будет снят, расход на билеты \(Money.format(amount)) удалится из бюджета, напоминания и Live Activity отключатся. Поездка вернётся к этапу планирования."
                        : "Маршрут будет снят с поездки, а этап вернётся к планированию. Параметры поездки и расписание останутся на месте."),
                    primaryButton: .destructive(Text("Отменить маршрут")) {
                        _ = appState.cancelSelectedRoute(tripID: tripID)
                    },
                    secondaryButton: .cancel(Text("Оставить"))
                )
            }
        }
    }

    private func cancelRouteButton(trip: Trip) -> some View {
        Button(role: .destructive) {
            Haptics.selection(enabled: appState.settings.hapticsEnabled)
            activeAlert = .cancelRoute(
                tripID: trip.id,
                ticketPurchased: trip.ticketPurchased,
                amount: trip.ticketAmount
            )
        } label: {
            Label("Отменить маршрут", systemImage: "xmark.circle")
                .frame(maxWidth: .infinity)
        }
        .secondaryAction()
        .accessibilityIdentifier("route.active.cancelRoute")
    }

    private func directionLine(title: String, tint: Color, segments: [TrainSegment]) -> some View {
        let stations = appState.allStations
        let first = segments.first
        let last = segments.last
        let times = "\(DateFormatters.time.string(from: first?.departure ?? Date())) – \(DateFormatters.time.string(from: last?.arrival ?? Date()))"
        let minutes = first.flatMap { start in last.map { RouteOption.minutes(from: start.departure, to: $0.arrival) } } ?? 0
        let chain = segments
            .map { "№\($0.trainNumber) \(stationShortName($0.fromStationID, stations: stations))→\(stationShortName($0.toStationID, stations: stations))" }
            .joined(separator: " · ")
        return HStack(alignment: .center, spacing: 10) {
            TagPill(
                text: title,
                icon: title == "Туда" ? "arrow.up.right.circle.fill" : "arrow.down.left.circle.fill",
                tint: tint,
                filled: true
            )
            VStack(alignment: .leading, spacing: 2) {
                Text("\(times) · \(DurationFormat.short(minutes: max(0, minutes)))")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
                Text(chain)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Results

    private func resultsSection(trip: Trip, options: [RouteOption], notes: [String], totalLegs: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Варианты маршрута",
                subtitle: "Найдено комбинаций: \(options.count) · плеч по расписанию: \(totalLegs)",
                icon: "point.topleft.down.to.point.bottomright.curvepath.fill"
            )

            HStack(spacing: 10) {
                sortMenu
                Spacer(minLength: 0)
                filterButton
            }

            quickFilterRow

            if filters.hasActiveFilters {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .foregroundStyle(Theme.accent)
                    Text(activeFilterSummary)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Сбросить") {
                        resetFilters()
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accent)
                    .accessibilityIdentifier("route.resetFilters")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Theme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            ForEach(notes, id: \.self) { note in
                NoticeBanner(text: note, icon: "info.circle.fill", tint: Theme.warning)
            }

            if options.isEmpty {
                emptyResults(trip)
            } else {
                LazyVStack(spacing: 14) {
                    ForEach(Array(options.indices.prefix(visibleCount)), id: \.self) { index in
                        routeCard(option: options[index], trip: trip, index: index)
                    }
                }
                if visibleCount < options.count {
                    Button {
                        withAnimation(motion.animationsEnabled ? .easeInOut(duration: 0.22) : nil) {
                            visibleCount = min(options.count, visibleCount + pageSize)
                        }
                    } label: {
                        Label("Показать ещё · осталось \(options.count - visibleCount)", systemImage: "chevron.down.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("route.showMore")
                }
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            ForEach(RouteSort.allCases) { sort in
                Button {
                    filters.sort = sort
                    Haptics.selection(enabled: appState.settings.hapticsEnabled)
                } label: {
                    if filters.sort == sort {
                        Label(sort.title, systemImage: "checkmark")
                    } else {
                        Text(sort.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down")
                Text(sortShortTitle(filters.sort))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
            .font(.system(.footnote, design: .rounded, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .glassSurface(cornerRadius: 16, interactive: true)
        }
        .accessibilityLabel("Сортировка: \(filters.sort.title)")
        .accessibilityIdentifier("route.sort")
    }

    private var filterButton: some View {
        Button {
            showFilters = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3")
                Text("Фильтры")
                if filters.advancedActiveCount > 0 {
                    Text("\(filters.advancedActiveCount)")
                        .font(.caption2.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.accent, in: Capsule())
                }
            }
            .font(.system(.footnote, design: .rounded, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .glassSurface(cornerRadius: 16, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Фильтры, активно \(filters.advancedActiveCount)")
        .accessibilityIdentifier("route.filters")
    }

    private var quickFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(QuickRouteFilter.allCases) { filter in
                    FilterChip(
                        title: filter.shortTitle,
                        icon: filter.icon,
                        isSelected: filters.quick == filter
                    ) {
                        Haptics.selection(enabled: appState.settings.hapticsEnabled)
                        withAnimation(motion.animationsEnabled ? .easeInOut(duration: 0.2) : nil) {
                            filters.quick = (filters.quick == filter && filter != .all) ? .all : filter
                            visibleCount = pageSize
                        }
                    }
                    .accessibilityIdentifier("route.quick.\(filter.rawValue)")
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var activeFilterSummary: String {
        var parts: [String] = []
        if filters.quick != .all { parts.append(filters.quick.title.lowercased()) }
        if filters.advancedActiveCount > 0 { parts.append("расширенных фильтров: \(filters.advancedActiveCount)") }
        return "Активно: " + parts.joined(separator: ", ")
    }

    private func sortShortTitle(_ sort: RouteSort) -> String {
        switch sort {
        case .recommended: return "Рекомендуемые"
        case .fastest: return "Быстрее"
        case .cheapest: return "Дешевле"
        case .maxCityTime: return "Больше в городе"
        case .earlyHome: return "Раньше домой"
        case .minTransfers: return "Меньше пересадок"
        }
    }

    private func resetFilters() {
        Haptics.selection(enabled: appState.settings.hapticsEnabled)
        withAnimation(motion.animationsEnabled ? .easeInOut(duration: 0.2) : nil) {
            filters.resetAll()
            visibleCount = pageSize
        }
    }

    @ViewBuilder
    private func emptyResults(_ trip: Trip) -> some View {
        if appState.schedule.segments.isEmpty {
            EmptyStateCard(
                icon: "tray.fill",
                title: "Расписание пусто",
                message: "В текущем снимке нет сегментов. Обновите расписание или сбросьте кэш к встроенному снимку в настройках.",
                actionTitle: "Открыть настройки",
                action: { showSettings = true }
            )
        } else if filters.hasActiveFilters {
            EmptyStateCard(
                icon: "line.3.horizontal.decrease.circle.fill",
                title: "Под эти фильтры маршрутов нет",
                message: "Попробуйте ослабить фильтры или сбросить их. Расписание и параметры поездки при этом не меняются.",
                actionTitle: "Сбросить фильтры",
                action: { resetFilters() }
            )
        } else {
            EmptyStateCard(
                icon: "tram.tunnel.fill",
                title: "Подходящих маршрутов нет",
                message: "На выбранные даты не нашлось комбинаций «туда и обратно» из доступных для продажи поездов. Проверьте даты поездки или обновите расписание.",
                actionTitle: "Изменить параметры поездки",
                action: { editorTarget = TripEditorTarget(trip: trip) }
            )
        }
    }

    // MARK: - Route card

    private func routeCard(option: RouteOption, trip: Trip, index: Int) -> some View {
        let isSelected = trip.selectedRoute?.id == option.id
        let isPurchased = trip.ticketPurchased
        let canReplace = isPurchased && !isSelected && appState.canChangeRoute(trip)
        let priceText = option.pricedTotal.map { Money.format($0) } ?? "Цена не указана"
        return CardShell(padding: 16, tint: isSelected ? Theme.accent.opacity(0.55) : nil) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(priceText)
                            .font(.system(.title2, design: .rounded, weight: .heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .monospacedDigit()
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Text("за билеты туда и обратно по расписанию")
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 6) {
                        DataStatusBadge(status: option.dataStatus, compact: true)
                        if isSelected {
                            TagPill(
                                text: isPurchased ? "Куплены" : "Выбран",
                                icon: "checkmark.circle.fill",
                                tint: isPurchased ? Theme.positive : Theme.accent,
                                filled: true
                            )
                        }
                    }
                }

                VStack(spacing: 8) {
                    routeLegSummary(
                        title: "Туда",
                        icon: "arrow.up.right.circle.fill",
                        tint: Theme.accent,
                        segments: option.outbound,
                        transferStationID: option.outboundTransferStationID
                    )
                    HairlineDivider()
                    routeLegSummary(
                        title: "Обратно",
                        icon: "arrow.down.left.circle.fill",
                        tint: Theme.violet,
                        segments: option.inbound,
                        transferStationID: option.inboundTransferStationID
                    )
                }
                .padding(12)
                .background(Theme.surfaceMuted.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                FlowLayout(spacing: 6) {
                    TagPill(
                        text: option.transferCount == 0 ? "Без пересадок" : "Пересадок: \(option.transferCount)",
                        icon: "arrow.triangle.swap",
                        tint: option.transferCount == 0 ? Theme.positive : (option.transferRisk(minimumMinutes: trip.minimumTransferMinutes) == .comfortable ? Theme.accent : Theme.warning)
                    )
                    TagPill(
                        text: "В городе \(DurationFormat.short(minutes: option.cityStayMinutes))",
                        icon: "building.2.fill",
                        tint: Theme.violet
                    )
                    TagPill(
                        text: "В пути \(DurationFormat.short(minutes: option.totalTravelMinutes))",
                        icon: "timer",
                        tint: Theme.cyan
                    )
                    if option.hasConfirmedSeatsForAllSegments {
                        TagPill(text: "Места подтверждены", icon: "chair.lounge.fill", tint: Theme.positive)
                    } else {
                        TagPill(text: "Места указаны не для всех поездов", icon: "questionmark.circle.fill", tint: Theme.textSecondary)
                    }
                    if option.outboundTransferMinutes != nil || option.inboundTransferMinutes != nil {
                        if option.transferRisk(minimumMinutes: trip.minimumTransferMinutes) == .tight {
                            TagPill(text: "Короткая пересадка", icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                        }
                    }
                }

                cardAction(option: option, isSelected: isSelected, isPurchased: isPurchased, canReplace: canReplace)
            }
        }
        .accessibilityIdentifier("route.card.\(index)")
    }

    private func routeLegSummary(
        title: String,
        icon: String,
        tint: Color,
        segments: [TrainSegment],
        transferStationID: String?
    ) -> some View {
        let stations = appState.allStations
        let first = segments.first
        let last = segments.last
        let duration = first.flatMap { start in last.map { RouteOption.minutes(from: start.departure, to: $0.arrival) } } ?? 0
        var chain = segments
            .map { "№\($0.trainNumber) \(stationShortName($0.fromStationID, stations: stations)) → \(stationShortName($0.toStationID, stations: stations))" }
            .joined(separator: ", затем ")
        if let hub = transferStationID, segments.count >= 2 {
            let layover = RouteOption.minutes(from: segments[0].arrival, to: segments[1].departure)
            chain += " · пересадка \(stationShortName(hub, stations: stations)) \(DurationFormat.short(minutes: max(0, layover)))"
        }
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(tint)
                    Spacer(minLength: 4)
                    Text(legTimesText(segments))
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                }
                Text("\(chain) · \(DurationFormat.short(minutes: max(0, duration)))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func legTimesText(_ segments: [TrainSegment]) -> String {
        guard let first = segments.first, let last = segments.last else { return "—" }
        var text = "\(DateFormatters.time.string(from: first.departure)) → \(DateFormatters.time.string(from: last.arrival))"
        let days = Int(BelarusTime.startOfDay(last.arrival).timeIntervalSince(BelarusTime.startOfDay(first.departure)) / 86_400)
        if days > 0 {
            text += " (+\(days) дн.)"
        }
        return text
    }

    @ViewBuilder
    private func cardAction(option: RouteOption, isSelected: Bool, isPurchased: Bool, canReplace: Bool) -> some View {
        if isSelected {
            if isPurchased {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(Theme.positive)
                    Text("Билеты подтверждены · маршрут закреплён")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.positive)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    detailIconButton(option: option, identifier: "route.card.info")
                }
                .padding(.vertical, 2)
            } else {
                HStack(spacing: 8) {
                    Button {
                        ticketOption = option
                    } label: {
                        Label("Я купил билеты", systemImage: "ticket.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("route.card.confirmTickets")
                    detailIconButton(option: option, identifier: "route.card.info")
                }
            }
        } else if isPurchased {
            HStack(spacing: 8) {
                if canReplace {
                    Button {
                        detailOption = option
                    } label: {
                        Label("Заменить маршрут", systemImage: "arrow.triangle.swap")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("route.card.replace")
                } else {
                    Label("Замена недоступна после отправления", systemImage: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                detailIconButton(option: option, identifier: "route.card.info")
            }
        } else {
            HStack(spacing: 8) {
                Button {
                    select(option)
                } label: {
                    Label("Выбрать маршрут", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("route.card.select")
                detailIconButton(option: option, identifier: "route.card.info")
            }
        }
    }

    private func detailIconButton(option: RouteOption, identifier: String) -> some View {
        Button {
            detailOption = option
        } label: {
            Image(systemName: "info.circle")
                .font(.headline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 50, height: 50)
                .glassSurface(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Подробнее о маршруте")
        .accessibilityIdentifier(identifier)
    }

    private func select(_ option: RouteOption) {
        guard let trip = appState.activeTrip else { return }
        if appState.selectRoute(tripID: trip.id, option: option) {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
        } else {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
        }
    }

    // MARK: - No trips

    private var emptyTrips: some View {
        ScrollView {
            VStack(spacing: 16) {
                EmptyStateCard(
                    icon: "plus.circle.fill",
                    title: "Поездок пока нет",
                    message: "Создайте первую поездку: укажите станции, даты и бюджет — приложение подберёт маршруты по расписанию.",
                    actionTitle: "Новая поездка",
                    action: { editorTarget = TripEditorTarget(trip: nil) }
                )
                Button {
                    showSettings = true
                } label: {
                    Label("Открыть настройки", systemImage: "gearshape.fill")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("route.openSettingsEmpty")
            }
            .padding(.horizontal, 18)
            .padding(.top, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }
}

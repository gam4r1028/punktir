import SwiftUI

/// Подробная карточка маршрута: оба направления, тарифы и места, сравнение
/// с бюджетом, источник данных и действия выбора/покупки/замены.
struct RouteDetailSheet: View {
    let option: RouteOption

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.motionSettings) private var motion

    @State private var showTicketSheet = false
    @State private var showReplaceConfirm = false
    @State private var showCancelConfirm = false

    private var trip: Trip? { appState.activeTrip }
    private var isSelected: Bool { trip?.selectedRoute?.id == option.id }
    private var isPurchased: Bool { trip?.ticketPurchased ?? false }
    private var canReplace: Bool {
        guard let trip else { return false }
        return trip.ticketPurchased && !isSelected && appState.canChangeRoute(trip)
    }
    private var price: Double { option.pricedTotal ?? 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    priceHeader
                    budgetCard
                    routeCard
                    faresCard
                    sourceCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Маршрут")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                actionArea
            }
            .sheet(isPresented: $showTicketSheet) {
                TicketConfirmSheet(option: option)
                    .environmentObject(appState)
            }
            .alert("Заменить маршрут?", isPresented: $showReplaceConfirm) {
                Button("Отмена", role: .cancel) {}
                Button("Заменить", role: .destructive) {
                    replaceRoute()
                }
            } message: {
                Text(replaceMessage)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Header

    private var priceHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Стоимость билетов по расписанию")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.82))
                    Text(Money.format(price))
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text("Минимальные доступные тарифы, туда и обратно")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer(minLength: 8)
                DataStatusBadge(status: option.dataStatus, compact: true)
                    .background(Color.white.opacity(0.92), in: Capsule())
            }
            HStack(spacing: 6) {
                headerPill(
                    text: option.transferCount == 0 ? "Без пересадок" : "Пересадок: \(option.transferCount)",
                    icon: "arrow.triangle.swap"
                )
                headerPill(
                    text: "В городе \(DurationFormat.short(minutes: option.cityStayMinutes))",
                    icon: "building.2.fill"
                )
            }
            HStack(spacing: 6) {
                headerPill(text: "В пути \(DurationFormat.short(minutes: option.totalTravelMinutes))", icon: "timer")
                if let minLayover = option.minimumLayoverMinutes, option.transferCount > 0 {
                    headerPill(
                        text: "Пересадка от \(DurationFormat.short(minutes: minLayover))",
                        icon: option.transferRisk(minimumMinutes: trip?.minimumTransferMinutes ?? 20) == .comfortable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
        }
    }

    private func headerPill(text: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
            Text(text)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.15), in: Capsule())
    }

    // MARK: - Budget

    @ViewBuilder
    private var budgetCard: some View {
        if let trip {
            let summary = BudgetService.summary(for: trip)
            CardShell {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Бюджет поездки", icon: "banknote.fill")
                    if trip.ticketPurchased, isSelected {
                        DetailRow(title: "Билеты в бюджете", value: Money.format(trip.ticketAmount), icon: "ticket.fill")
                        DetailRow(title: "Потрачено всего", value: Money.format(summary.spent), icon: "cart.fill")
                        DetailRow(title: summary.isOverBudget ? "Перерасход" : "Осталось", value: Money.format(abs(summary.remaining)), icon: summary.isOverBudget ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    } else if trip.ticketPurchased, canReplace {
                        let delta = price - trip.ticketAmount
                        DetailRow(title: "Сейчас в бюджете за билеты", value: Money.format(trip.ticketAmount), icon: "ticket.fill")
                        DetailRow(title: "Станет после замены", value: Money.format(price), icon: "arrow.triangle.swap")
                        DetailRow(title: "Изменение", value: Money.signed(delta), icon: delta > 0.005 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                        if summary.remaining - delta < -0.005 {
                            NoticeBanner(
                                text: "После замены расходы превысят бюджет на \(Money.format(abs(summary.remaining - delta))). Это не запрет, но бюджет придётся поправить.",
                                icon: "exclamationmark.triangle.fill",
                                tint: Theme.warning
                            )
                        }
                    } else {
                        let after = summary.remaining - price
                        DetailRow(title: "Бюджет", value: Money.format(trip.budgetTotal), icon: "banknote.fill")
                        DetailRow(title: "Уже потрачено", value: Money.format(summary.spent), icon: "cart.fill")
                        DetailRow(title: "Останется после покупки билетов", value: Money.format(after), icon: after < 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        if after < -0.005 {
                            NoticeBanner(
                                text: "Билеты по этому маршруту превышают свободный остаток на \(Money.format(abs(after))). Бюджет можно изменить во вкладке «Компаньон».",
                                icon: "exclamationmark.triangle.fill",
                                tint: Theme.warning
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Route

    private var routeCard: some View {
        CardShell {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Маршрут туда и обратно", subtitle: "Время указано по Беларуси (Europe/Minsk).", icon: "point.topleft.down.to.point.bottomright.curvepath.fill")
                DirectionSummaryView(
                    title: "Туда",
                    date: trip?.outboundDate ?? option.outboundDeparture,
                    segments: option.outbound,
                    stations: appState.allStations,
                    minimumTransferMinutes: trip?.minimumTransferMinutes ?? 20
                )
                HairlineDivider()
                DirectionSummaryView(
                    title: "Обратно",
                    date: trip?.returnDate ?? option.returnDeparture,
                    segments: option.inbound,
                    stations: appState.allStations,
                    minimumTransferMinutes: trip?.minimumTransferMinutes ?? 20,
                    tint: Theme.violet
                )
            }
        }
    }

    // MARK: - Fares

    private var faresCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Поезда, тарифы и места", subtitle: "Данные не дополняются вручную: показано только то, что вернул источник.", icon: "ticket.fill")
            ForEach(option.allSegments.indices, id: \.self) { index in
                let segment = option.allSegments[index]
                CardShell(padding: 16) {
                    SegmentFaresBlock(segment: segment, stations: appState.allStations)
                }
            }
        }
    }

    // MARK: - Source

    private var sourceCard: some View {
        CardShell {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Источник данных", icon: "checkmark.shield.fill")
                HStack(spacing: 8) {
                    DataStatusBadge(status: option.dataStatus)
                    Spacer(minLength: 0)
                }
                Text(option.dataStatus.detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let fetchedAt = option.fetchedAt {
                    DetailRow(title: "Получено", value: DateFormatters.full.string(from: fetchedAt), icon: "clock.arrow.circlepath")
                }
                DetailRow(title: "Способ", value: option.dataMethods.map(\.title).joined(separator: ", "), icon: "network")
                Text(seatsHonestyText)
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if let url = URL(string: "https://pass.rw.by/") {
                    Link(destination: url) {
                        Label("Проверить на pass.rw.by", systemImage: "safari.fill")
                            .font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private var seatsHonestyText: String {
        if option.hasConfirmedSeatsForAllSegments {
            return "Источник указал наличие мест для каждого сегмента. Количество мест может измениться в любой момент — перед покупкой проверяйте pass.rw.by."
        }
        return "Для части поездов (обычно региональных) сайт не публикует количество мест. Приложение показывает «наличие мест не указано» и не придумывает цифры."
    }

    // MARK: - Actions

    @ViewBuilder
    private var actionArea: some View {
        VStack(spacing: 8) {
            if let trip {
                if trip.isCompleted {
                    Label("Поездка в архиве — действия с билетами недоступны", systemImage: "archivebox.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                } else if !trip.ticketPurchased {
                    if isSelected {
                        Button {
                            showTicketSheet = true
                        } label: {
                            Label("Я купил билеты", systemImage: "ticket.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .prominentAction()
                        .accessibilityIdentifier("routeDetail.confirmTickets")
                        Button(role: .destructive) {
                            showCancelConfirm = true
                        } label: {
                            Label("Отменить выбор маршрута", systemImage: "xmark.circle")
                                .frame(maxWidth: .infinity)
                        }
                        .secondaryAction()
                        .accessibilityIdentifier("routeDetail.cancelSelection")
                        .alert("Отменить выбранный маршрут?", isPresented: $showCancelConfirm) {
                            Button("Оставить", role: .cancel) {}
                            Button("Отменить маршрут", role: .destructive) {
                                if appState.cancelSelectedRoute(tripID: trip.id) {
                                    Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
                                    dismiss()
                                }
                            }
                        } message: {
                            Text("Маршрут будет снят с поездки, а этап вернётся к планированию. Параметры поездки и расписание останутся на месте.")
                        }
                        Text("Выбор маршрута ещё не покупка. Подтверждение добавит билеты в бюджет и включит напоминания.")
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .multilineTextAlignment(.center)
                    } else {
                        Button {
                            selectRoute()
                        } label: {
                            Label("Выбрать маршрут", systemImage: "checkmark.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .prominentAction()
                        .accessibilityIdentifier("routeDetail.select")
                        Text("После выбора вернитесь к карточке маршрута и нажмите «Я купил билеты».")
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .multilineTextAlignment(.center)
                    }
                } else if isSelected {
                    Label("Билеты подтверждены · маршрут закреплён", systemImage: "checkmark.seal.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.positive)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                } else if canReplace {
                    Button {
                        showReplaceConfirm = true
                    } label: {
                        Label("Заменить маршрут", systemImage: "arrow.triangle.swap")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("routeDetail.replace")
                    Text("Замена изменит расход на билеты в бюджете и перенастроит напоминания.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                } else {
                    Label("Маршрут нельзя заменить после отправления", systemImage: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            HairlineDivider()
        }
    }

    private var replaceMessage: String {
        guard let trip else { return "" }
        let delta = price - trip.ticketAmount
        if abs(delta) < 0.005 {
            return "Стоимость билетов не изменится. Напоминания и Live Activity будут перенастроены под новый маршрут."
        }
        return delta > 0
            ? "Новый маршрут дороже на \(Money.format(delta)). Расход на билеты в бюджете увеличится."
            : "Новый маршрут дешевле на \(Money.format(abs(delta))). Расход на билеты в бюджете уменьшится."
    }

    private func selectRoute() {
        guard let trip else { return }
        if appState.selectRoute(tripID: trip.id, option: option) {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
            dismiss()
        }
    }

    private func replaceRoute() {
        guard let trip else { return }
        if let delta = appState.changeRoute(tripID: trip.id, option: option) {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: delta > 0.005 ? .warning : .success)
            dismiss()
        } else {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
        }
    }
}

/// Подтверждение покупки билетов. Приложение не оформляет билеты: пользователь
/// фиксирует факт покупки и фактическую цену, а приложение добавляет расход,
/// напоминания и Live Activity.
struct TicketConfirmSheet: View {
    let option: RouteOption

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var priceText: String
    @State private var validationMessage: String?

    init(option: RouteOption) {
        self.option = option
        let initial = option.pricedTotal.map { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? ""
        _priceText = State(initialValue: initial)
    }

    private var trip: Trip? { appState.activeTrip }
    private var parsedPrice: Double? { AppNumberField.parse(priceText) }
    private var scheduledPrice: Double? { option.pricedTotal }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            IconBadge(systemName: "ticket.fill", tint: .white, size: 48)
                                .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Подтверждение покупки")
                                    .font(.system(.title3, design: .rounded, weight: .bold))
                                    .foregroundStyle(.white)
                                Text("Билеты уже у вас на руках?")
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                        }
                        Text("«Пунктир» не покупает билеты и не оплачивает их. Здесь вы только отмечаете факт покупки, чтобы бюджет, напоминания и сопровождение работали по факту.")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                    if let trip {
                        CardShell {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionHeader(title: "Что подтверждаем", icon: "list.bullet.clipboard.fill")
                                DetailRow(title: "Маршрут", value: "\(appState.stationName(id: trip.originStationID)) — \(appState.stationName(id: trip.destinationStationID))", icon: "point.topleft.down.to.point.bottomright.curvepath.fill")
                                DetailRow(title: "Туда", value: "\(DateFormatters.dayWithWeekday.string(from: option.outboundDeparture)), \(DateFormatters.time.string(from: option.outboundDeparture))–\(DateFormatters.time.string(from: option.outboundArrival))", icon: "calendar")
                                DetailRow(title: "Обратно", value: "\(DateFormatters.dayWithWeekday.string(from: option.returnDeparture)), \(DateFormatters.time.string(from: option.returnDeparture))–\(DateFormatters.time.string(from: option.returnArrival))", icon: "calendar.badge.clock")
                                DetailRow(title: "Поезда", value: option.allSegments.map { "№\($0.trainNumber)" }.joined(separator: " · "), icon: "tram.fill")
                                DetailRow(title: "Цена по расписанию", value: scheduledPrice.map { Money.format($0) } ?? "Не указана", icon: "doc.text.magnifyingglass")
                            }
                        }
                    }

                    CardShell {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Сколько вы заплатили", subtitle: "Если цена отличается от расписания, укажите фактическую сумму — она попадёт в бюджет.", icon: "banknote.fill")
                            AppNumberField(title: "Фактическая стоимость билетов", placeholder: "Например, 35,20", text: $priceText, icon: "tenge", suffix: "BYN")
                                .accessibilityIdentifier("ticketConfirm.price")
                            if let message = priceComparisonText {
                                NoticeBanner(text: message.text, icon: message.icon, tint: message.tint)
                            }
                            if let validationMessage {
                                NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.danger)
                            }
                        }
                    }

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Что произойдёт после подтверждения", systemImage: "sparkles")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Theme.textPrimary)
                            bullet("Расход на билеты появится в бюджете поездки.")
                            bullet("Напоминания о выходе на вокзал, пересадках и возвращении будут запланированы локально.")
                            bullet("Live Activity и сопровождение этапов включатся автоматически по расписанию.")
                            bullet("Отменить подтверждение можно до отправления, пока поездка в фазе подготовки.")
                        }
                    }

                    if let url = URL(string: "https://pass.rw.by/") {
                        Link(destination: url) {
                            Label("Купить билеты на официальном сайте pass.rw.by", systemImage: "safari.fill")
                                .font(.footnote.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .foregroundStyle(Theme.accent)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Покупка билетов")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                        .foregroundStyle(Color.secondaryTextColor)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    Button {
                        confirm()
                    } label: {
                        Label(confirmButtonTitle, systemImage: "checkmark.seal.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("ticketConfirm.submit")
                    Button("Я пока не купил(а) билеты") { dismiss() }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
                .overlay(alignment: .top) { HairlineDivider() }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var confirmButtonTitle: String {
        if let parsedPrice, parsedPrice >= 0 {
            return "Подтвердить покупку · \(Money.format(parsedPrice))"
        }
        return "Укажите стоимость билетов"
    }

    private var priceComparisonText: (text: String, icon: String, tint: Color)? {
        guard let scheduled = scheduledPrice, let parsed = parsedPrice, parsed >= 0 else { return nil }
        let delta = parsed - scheduled
        if abs(delta) < 0.005 {
            return ("Совпадает с ценой расписания. В бюджет будет добавлено \(Money.format(parsed)).", "checkmark.circle.fill", Theme.positive)
        }
        return ("Отклонение от расписания: \(Money.signed(delta)). В бюджет попадёт фактическая сумма \(Money.format(parsed)).", "info.circle.fill", Theme.warning)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Theme.positive)
                .padding(.top, 1)
            Text(text)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func confirm() {
        guard let trip else { return }
        guard let parsed = parsedPrice, parsed >= 0 else {
            validationMessage = "Введите фактическую стоимость билетов числом, например 35,20. Если билеты бесплатные, укажите 0."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        validationMessage = nil
        let override: Double?
        if let scheduled = scheduledPrice, abs(scheduled - parsed) < 0.005 {
            override = nil
        } else {
            override = parsed
        }
        if appState.confirmTickets(tripID: trip.id, priceOverride: override) {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
            dismiss()
        } else {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
        }
    }
}

private extension Color {
    /// Вспомогательный цвет для текстовых кнопок в навигационных панелях.
    static var secondaryTextColor: Color { Theme.textSecondary }
}

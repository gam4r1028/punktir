import SwiftUI

/// Быстрые фильтры над результатами поиска. Они не меняют расписание и лишь
/// сужают выдачу; выбранный фильтр всегда виден на чипе.
enum QuickRouteFilter: String, CaseIterable, Identifiable {
    case all
    case direct
    case withSeats
    case withinBudget
    case comfortable

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "Все"
        case .direct: return "Без пересадок"
        case .withSeats: return "С подтверждёнными местами"
        case .withinBudget: return "В бюджет поездки"
        case .comfortable: return "Удобные пересадки"
        }
    }

    var shortTitle: String {
        switch self {
        case .all: return "Все"
        case .direct: return "Прямые"
        case .withSeats: return "С местами"
        case .withinBudget: return "В бюджет"
        case .comfortable: return "Удобные пересадки"
        }
    }

    var icon: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .direct: return "arrow.right"
        case .withSeats: return "chair.lounge.fill"
        case .withinBudget: return "banknote"
        case .comfortable: return "clock.badge.checkmark"
        }
    }
}

/// Состояние расширенных фильтров и сортировки. Хранится локально во вкладке
/// «Маршрут»; при смене поездки сбрасывается к безопасным значениям.
struct RouteFilterState: Equatable {
    var sort: RouteSort = .recommended
    var quick: QuickRouteFilter = .all

    var transferHub: TransferHub = .any
    var maxPriceEnabled: Bool = false
    var maxPrice: Double = 300

    var minCityMinutes: Int = 0

    var maxTravelEnabled: Bool = false
    var maxTravelMinutes: Int = 600

    var outboundWindowEnabled: Bool = false
    var outboundEarliest: Date = BelarusTime.date(day: Date(), hour: 0, minute: 0)
    var outboundLatest: Date = BelarusTime.date(day: Date(), hour: 23, minute: 59)

    var returnWindowEnabled: Bool = false
    var returnEarliest: Date = BelarusTime.date(day: Date(), hour: 0, minute: 0)
    var returnLatest: Date = BelarusTime.date(day: Date(), hour: 23, minute: 59)

    var returnDeadlineEnabled: Bool = false
    var returnDeadline: Date = BelarusTime.date(day: Date(), hour: 21, minute: 0)

    var allowedTrainTypes: Set<TrainType> = Set(TrainType.allCases)
    var confirmedSeatsOnly: Bool = false

    /// Количество активных расширенных фильтров (без сортировки и быстрых чипов).
    var advancedActiveCount: Int {
        var count = 0
        if transferHub != .any { count += 1 }
        if maxPriceEnabled { count += 1 }
        if minCityMinutes > 0 { count += 1 }
        if maxTravelEnabled { count += 1 }
        if outboundWindowEnabled { count += 1 }
        if returnWindowEnabled { count += 1 }
        if returnDeadlineEnabled { count += 1 }
        if allowedTrainTypes != Set(TrainType.allCases) { count += 1 }
        if confirmedSeatsOnly { count += 1 }
        return count
    }

    var hasActiveFilters: Bool {
        quick != .all || advancedActiveCount > 0
    }

    mutating func resetAdvanced() {
        let keepSort = sort
        let keepQuick = quick
        self = RouteFilterState()
        sort = keepSort
        quick = keepQuick
    }

    mutating func resetAll() {
        let keepSort = sort
        self = RouteFilterState()
        sort = keepSort
    }

    /// Собирает запрос для поисковика. Быстрые фильтры имеют приоритет над
    /// конфликтующими расширенными настройками (например, «Прямые» + «Через Жлобин»).
    func makeQuery(for trip: Trip) -> SearchQuery {
        let effectiveHub: TransferHub = quick == .direct ? .directOnly : transferHub
        let effectiveMaxPrice: Double?
        if quick == .withinBudget {
            effectiveMaxPrice = trip.budgetTotal
        } else if maxPriceEnabled {
            effectiveMaxPrice = maxPrice
        } else {
            effectiveMaxPrice = nil
        }
        let effectiveMinTransfer = quick == .comfortable
            ? max(trip.minimumTransferMinutes, 25)
            : trip.minimumTransferMinutes

        let outboundWindow: TimeWindow
        if outboundWindowEnabled {
            let start = BelarusTime.minutesOfDay(outboundEarliest)
            let end = BelarusTime.minutesOfDay(outboundLatest)
            outboundWindow = start <= end
                ? TimeWindow(earliestMinutes: start, latestMinutes: end)
                : TimeWindow()
        } else {
            outboundWindow = TimeWindow()
        }

        let returnWindow: TimeWindow
        if returnWindowEnabled {
            let start = BelarusTime.minutesOfDay(returnEarliest)
            let end = BelarusTime.minutesOfDay(returnLatest)
            returnWindow = start <= end
                ? TimeWindow(earliestMinutes: start, latestMinutes: end)
                : TimeWindow()
        } else {
            returnWindow = TimeWindow()
        }

        let types = allowedTrainTypes.isEmpty ? Set(TrainType.allCases) : allowedTrainTypes
        return SearchQuery(
            originStationID: trip.originStationID,
            destinationStationID: trip.destinationStationID,
            outboundDate: trip.outboundDate,
            returnDate: trip.returnDate,
            transferHub: effectiveHub,
            maxPrice: effectiveMaxPrice,
            minCityMinutes: minCityMinutes,
            minTransferMinutes: effectiveMinTransfer,
            maxTravelMinutes: maxTravelEnabled ? maxTravelMinutes : nil,
            outboundWindow: outboundWindow,
            returnWindow: returnWindow,
            returnArrivalDeadlineMinutesFromReturnDay: returnDeadlineEnabled ? BelarusTime.minutesOfDay(returnDeadline) : nil,
            allowedTrainTypes: types,
            confirmedSeatsOnly: confirmedSeatsOnly || quick == .withSeats
        )
    }
}

/// Лист расширенных фильтров. Изменения применяются сразу к переданному
/// состоянию, поэтому после закрытия список пересчитывается.
struct RouteFiltersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var filters: RouteFilterState
    let budget: Double
    let minimumTransferMinutes: Int

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    CardShell {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Сортировка", icon: "arrow.up.arrow.down")
                            Picker("Сортировка", selection: $filters.sort) {
                                ForEach(RouteSort.allCases) { sort in
                                    Text(sort.title).tag(sort)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(Theme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    CardShell {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Пересадки", icon: "arrow.triangle.swap")
                            Picker("Пересадка", selection: $filters.transferHub) {
                                ForEach(TransferHub.allCases) { hub in
                                    Text(hub.title).tag(hub)
                                }
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("filters.hub")
                            Text("Минимальный запас пересадки из параметров поездки: \(minimumTransferMinutes) мин. Быстрый фильтр «Удобные пересадки» поднимает порог до 25 минут.")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                            ToggleRow(
                                title: "Только с подтверждёнными местами",
                                subtitle: "Скрывает региональные поезда, для которых сайт не указывает количество мест.",
                                icon: "chair.lounge.fill",
                                isOn: $filters.confirmedSeatsOnly
                            )
                        }
                    }

                    CardShell {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Цена и время", icon: "banknote.fill")
                            ToggleRow(title: "Ограничить цену билетов", subtitle: "Сумма туда и обратно по минимальным тарифам.", icon: "tenge", isOn: $filters.maxPriceEnabled)
                            if filters.maxPriceEnabled {
                                HStack(spacing: 10) {
                                    Slider(value: $filters.maxPrice, in: 10...max(20, max(filters.maxPrice, budget * 2.5)), step: 5)
                                        .tint(Theme.accent)
                                    Text("\(Int(filters.maxPrice)) BYN")
                                        .font(.system(.subheadline, design: .rounded, weight: .bold).monospacedDigit())
                                        .foregroundStyle(Theme.accent)
                                        .frame(minWidth: 78, alignment: .trailing)
                                }
                            }
                            HairlineDivider()
                            Stepper(value: $filters.minCityMinutes, in: 0...1440, step: 30) {
                                HStack {
                                    Text("Минимум времени в городе")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.textSecondary)
                                    Spacer()
                                    Text(filters.minCityMinutes == 0 ? "Не важно" : DurationFormat.short(minutes: filters.minCityMinutes))
                                        .font(.system(.footnote, design: .rounded, weight: .bold).monospacedDigit())
                                        .foregroundStyle(Theme.textPrimary)
                                }
                            }
                            HairlineDivider()
                            ToggleRow(title: "Ограничить время в пути", subtitle: "Суммарно туда и обратно.", icon: "timer", isOn: $filters.maxTravelEnabled)
                            if filters.maxTravelEnabled {
                                Stepper(value: $filters.maxTravelMinutes, in: 60...2880, step: 30) {
                                    HStack {
                                        Text("Максимум в пути")
                                            .font(.footnote)
                                            .foregroundStyle(Theme.textSecondary)
                                        Spacer()
                                        Text(DurationFormat.short(minutes: filters.maxTravelMinutes))
                                            .font(.system(.footnote, design: .rounded, weight: .bold).monospacedDigit())
                                            .foregroundStyle(Theme.textPrimary)
                                    }
                                }
                            }
                        }
                    }

                    CardShell {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Временные окна", subtitle: "Время отправления по Беларуси (Europe/Minsk).", icon: "clock.fill")
                            ToggleRow(title: "Туда: удобное отправление", icon: "tram.fill", isOn: $filters.outboundWindowEnabled)
                            if filters.outboundWindowEnabled {
                                HStack(spacing: 12) {
                                    timePicker(title: "С", selection: $filters.outboundEarliest)
                                    timePicker(title: "До", selection: $filters.outboundLatest)
                                }
                            }
                            HairlineDivider()
                            ToggleRow(title: "Обратно: удобное отправление", icon: "arrow.uturn.backward.circle.fill", isOn: $filters.returnWindowEnabled)
                            if filters.returnWindowEnabled {
                                HStack(spacing: 12) {
                                    timePicker(title: "С", selection: $filters.returnEarliest)
                                    timePicker(title: "До", selection: $filters.returnLatest)
                                }
                            }
                            HairlineDivider()
                            ToggleRow(title: "Приехать домой не позже", icon: "house.fill", isOn: $filters.returnDeadlineEnabled)
                            if filters.returnDeadlineEnabled {
                                timePicker(title: "Время прибытия домой", selection: $filters.returnDeadline)
                            }
                        }
                    }

                    CardShell {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Типы поездов", icon: "train.side.front.car")
                            ForEach(TrainType.allCases) { type in
                                Button {
                                    toggle(type)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: filters.allowedTrainTypes.contains(type) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(filters.allowedTrainTypes.contains(type) ? Theme.accent : Theme.textTertiary)
                                        Image(systemName: type.icon)
                                            .foregroundStyle(Theme.textSecondary)
                                            .frame(width: 20)
                                        Text(type.title)
                                            .font(.subheadline)
                                            .foregroundStyle(Theme.textPrimary)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(filters.allowedTrainTypes.contains(type) ? .isSelected : [])
                            }
                            if filters.allowedTrainTypes.isEmpty {
                                NoticeBanner(text: "Не выбран ни один тип — будут показаны все поезда.", icon: "info.circle.fill", tint: Theme.warning)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 26)
            }
            .background(AppBackground())
            .navigationTitle("Фильтры маршрута")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Сбросить") {
                        filters.resetAdvanced()
                        Haptics.selection(enabled: true)
                    }
                    .foregroundStyle(Theme.accent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func timePicker(title: String, selection: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            DatePicker(title, selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(Theme.accent)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        }
    }

    private func toggle(_ type: TrainType) {
        if filters.allowedTrainTypes.contains(type) {
            filters.allowedTrainTypes.remove(type)
        } else {
            filters.allowedTrainTypes.insert(type)
        }
    }
}

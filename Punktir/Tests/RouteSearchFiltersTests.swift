import XCTest
@testable import Punktir

final class RouteSearchFiltersTests: XCTestCase {
    // MARK: - Вспомогательные снимки

    /// Поезд 642 прибывает в Жлобин в 09:00, поезд 604 уходит из Жлобина в 09:<secondDepartureMinute>.
    private func makeLayoverSnapshot(secondDepartureMinute: Int) -> ScheduleSnapshot {
        let segments: [TrainSegment] = [
            makeSegment(id: "2026-12-29-642-svetlogorsk-zhlobin", number: "642", from: "svetlogorsk", to: "zhlobin", dayKey: "2026-12-29", departureHour: 8, departureMinute: 0, durationMinutes: 60, price: 4.20),
            makeSegment(id: "2026-12-29-604-zhlobin-gomel", number: "604", from: "zhlobin", to: "gomel", dayKey: "2026-12-29", departureHour: 9, departureMinute: secondDepartureMinute, durationMinutes: 120, price: 7.80),
            makeSegment(id: "2026-12-30-603-gomel-svetlogorsk", number: "603", from: "gomel", to: "svetlogorsk", dayKey: "2026-12-30", departureHour: 18, departureMinute: 0, durationMinutes: 120, price: 9.10)
        ]
        return makeSnapshot(segments: segments)
    }

    /// Однодневная поездка 29 декабря: туда 07:00–08:00, обратно в указанное время (длительность 60 минут).
    private func makeSameDaySnapshot(inboundDepartureHour: Int, inboundDepartureMinute: Int) -> ScheduleSnapshot {
        let segments: [TrainSegment] = [
            makeSegment(id: "2026-12-29-642-svetlogorsk-gomel", number: "642", from: "svetlogorsk", to: "gomel", dayKey: "2026-12-29", departureHour: 7, departureMinute: 0, durationMinutes: 60, price: 8.42),
            makeSegment(id: "2026-12-29-603-gomel-svetlogorsk", number: "603", from: "gomel", to: "svetlogorsk", dayKey: "2026-12-29", departureHour: inboundDepartureHour, departureMinute: inboundDepartureMinute, durationMinutes: 60, price: 9.10)
        ]
        return makeSnapshot(segments: segments)
    }

    private func makeSameDayQuery() -> SearchQuery {
        var query = makeQuery(
            outboundDate: TestTime.minsk("2026-12-29"),
            returnDate: TestTime.minsk("2026-12-29")
        )
        query.transferHub = .directOnly
        return query
    }

    // MARK: - Минимальный запас пересадки

    func testMinTransferMinutesFiltersConnectingLegs() {
        let snapshot = makeFullSearchSnapshot()
        var query = makeQuery()
        query.minTransferMinutes = 45

        // Стыковка в Жлобине туда — 40 минут, обратно — 30 минут; при пороге 45 оба плеча отсекаются.
        let at45 = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(at45.outboundLegsCount, 2, "Прямой и через Калинковичи (стыковка 50 минут)")
        XCTAssertEqual(at45.inboundLegsCount, 1, "Только прямой обратный")
        XCTAssertEqual(cents(at45.options), [1752, 2060])

        // Ровно 50 минут стыковки в Калинковичах — допустимо.
        query.minTransferMinutes = 50
        let at50 = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(at50.outboundLegsCount, 2)
        XCTAssertEqual(cents(at50.options), [1752, 2060])

        query.minTransferMinutes = 51
        let at51 = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(at51.outboundLegsCount, 1)
        XCTAssertEqual(at51.inboundLegsCount, 1)
        XCTAssertEqual(cents(at51.options), [1752])
    }

    func testLayoverBoundaryAtRequestedMinimum() throws {
        var query = makeQuery()
        query.transferHub = .zhlobin

        // Стыковка 20 минут при требовании 20 минут — вариант строится.
        query.minTransferMinutes = 20
        let snapshot = makeLayoverSnapshot(secondDepartureMinute: 20)
        let first = try XCTUnwrap(snapshot.segments.first)
        let second = try XCTUnwrap(snapshot.segments.dropFirst().first)
        XCTAssertEqual(first.dayKey, query.outboundDayKey)
        XCTAssertTrue(first.isAvailableForSale)
        XCTAssertEqual(RouteOption.minutes(from: first.arrival, to: second.departure), 20)

        let twenty = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(twenty.outboundLegsCount, 1)
        XCTAssertEqual(twenty.options.count, 1)
        let option = try XCTUnwrap(twenty.options.first)
        XCTAssertEqual(try XCTUnwrap(option.pricedTotal), 21.10, accuracy: 0.0001)
        XCTAssertEqual(option.minimumLayoverMinutes, 20)
        XCTAssertEqual(option.transferRisk(minimumMinutes: 20), .comfortable)
        XCTAssertEqual(option.transferRisk(minimumMinutes: 21), .tight)

        // Тот же 20-минутный стык при требовании 21 минуты — уже не подходит.
        query.minTransferMinutes = 21
        let twentyOne = RouteSearchService.search(snapshot: makeLayoverSnapshot(secondDepartureMinute: 20), query: query)
        XCTAssertEqual(twentyOne.outboundLegsCount, 0)
        XCTAssertEqual(twentyOne.inboundLegsCount, 1)
        XCTAssertTrue(twentyOne.options.isEmpty)
        XCTAssertEqual(twentyOne.notes.count, 1)
        XCTAssertTrue(twentyOne.notes[0].contains("туда"))

        // Стыковка 10 минут не проходит при пороге 20…
        query.minTransferMinutes = 20
        let tenAt20 = RouteSearchService.search(snapshot: makeLayoverSnapshot(secondDepartureMinute: 10), query: query)
        XCTAssertEqual(tenAt20.outboundLegsCount, 0)
        XCTAssertTrue(tenAt20.options.isEmpty)

        // …но проходит при пороге 10 и честно считается короткой.
        query.minTransferMinutes = 10
        let tenAt10 = RouteSearchService.search(snapshot: makeLayoverSnapshot(secondDepartureMinute: 10), query: query)
        XCTAssertEqual(tenAt10.outboundLegsCount, 1)
        XCTAssertEqual(tenAt10.options.count, 1)
        let tight = try XCTUnwrap(tenAt10.options.first)
        XCTAssertEqual(tight.minimumLayoverMinutes, 10)
        XCTAssertEqual(tight.transferRisk(minimumMinutes: 10), .tight)
        XCTAssertEqual(tight.transferRisk(minimumMinutes: 20), .tight)
    }

    // MARK: - Время в городе и порядок возвращения

    func testCityStayIsMeasuredFromArrivalToReturnDeparture() throws {
        let snapshot = makeSameDaySnapshot(inboundDepartureHour: 20, inboundDepartureMinute: 10)
        var query = makeSameDayQuery()

        let result = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(result.options.count, 1)
        let option = try XCTUnwrap(result.options.first)
        XCTAssertEqual(option.outboundArrival, TestTime.minsk("2026-12-29", 8, 0))
        XCTAssertEqual(option.returnDeparture, TestTime.minsk("2026-12-29", 20, 10))
        XCTAssertEqual(option.cityStayMinutes, 730, "12 часов 10 минут")
        XCTAssertEqual(option.totalTravelMinutes, 120)
        XCTAssertEqual(option.dataStatus, .manual)

        query.minCityMinutes = 730
        XCTAssertEqual(RouteSearchService.search(snapshot: snapshot, query: query).options.count, 1)

        query.minCityMinutes = 731
        let filtered = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertTrue(filtered.options.isEmpty)
        XCTAssertTrue(filtered.notes.contains { $0.contains("не прошли фильтры") })
    }

    func testSameDayReturnDepartingBeforeArrivalIsExcluded() {
        var query = makeSameDayQuery()
        query.minCityMinutes = 0

        let early = RouteSearchService.search(snapshot: makeSameDaySnapshot(inboundDepartureHour: 7, inboundDepartureMinute: 30), query: query)
        XCTAssertEqual(early.outboundLegsCount, 1)
        XCTAssertEqual(early.inboundLegsCount, 1, "Обратный поезд существует, но уезжает раньше прибытия")
        XCTAssertTrue(early.options.isEmpty)

        let sameTime = RouteSearchService.search(snapshot: makeSameDaySnapshot(inboundDepartureHour: 8, inboundDepartureMinute: 0), query: query)
        XCTAssertEqual(sameTime.options.count, 1)
        XCTAssertEqual(sameTime.options.first?.cityStayMinutes, 0)
    }

    func testReturnDeadlineUsesStartOfReturnDay() {
        var query = makeSameDayQuery()
        // Обратный поезд отправляется в 20:10 и прибывает в 21:10.
        let snapshot = makeSameDaySnapshot(inboundDepartureHour: 20, inboundDepartureMinute: 10)

        query.returnArrivalDeadlineMinutesFromReturnDay = 21 * 60 + 10
        XCTAssertEqual(query.returnArrivalDeadline(), TestTime.minsk("2026-12-29", 21, 10))
        XCTAssertEqual(RouteSearchService.search(snapshot: snapshot, query: query).options.count, 1, "Прибытие ровно в срок разрешено")

        query.returnArrivalDeadlineMinutesFromReturnDay = 21 * 60 + 9
        XCTAssertTrue(RouteSearchService.search(snapshot: snapshot, query: query).options.isEmpty)
    }

    func testReturnDeadlineFiltersLateArrivalsOnFullSnapshot() {
        let snapshot = makeFullSearchSnapshot()
        var query = makeQuery()

        query.returnArrivalDeadlineMinutesFromReturnDay = 22 * 60
        XCTAssertEqual(query.returnArrivalDeadline(), TestTime.minsk("2026-12-30", 22, 0))
        let by22 = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(cents(by22.options), [1752, 2060, 2110], "Прибытие в 22:00 разрешено, в 23:15 — уже нет")

        query.returnArrivalDeadlineMinutesFromReturnDay = 23 * 60 + 15
        XCTAssertEqual(RouteSearchService.search(snapshot: snapshot, query: query).options.count, 6)

        query.returnArrivalDeadlineMinutesFromReturnDay = 21 * 60 + 59
        XCTAssertTrue(RouteSearchService.search(snapshot: snapshot, query: query).options.isEmpty)
    }

    // MARK: - Цена, длительность и окна отправления

    func testMaxPriceAndMaxTravelFilters() {
        let snapshot = makeFullSearchSnapshot()
        var query = makeQuery()

        query.maxPrice = 17.52
        XCTAssertEqual(cents(RouteSearchService.search(snapshot: snapshot, query: query).options), [1752])

        query.maxPrice = 20.60
        XCTAssertEqual(cents(RouteSearchService.search(snapshot: snapshot, query: query).options).sorted(), [1752, 2012, 2060])

        query.maxPrice = nil
        query.maxTravelMinutes = 340
        let travel340 = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(cents(travel340.options).sorted(), [1752, 2012])
        XCTAssertEqual(travel340.options.map(\.totalTravelMinutes).sorted(), [265, 340])

        query.maxTravelMinutes = 339
        XCTAssertEqual(cents(RouteSearchService.search(snapshot: snapshot, query: query).options), [1752])

        query.maxTravelMinutes = 440
        XCTAssertEqual(cents(RouteSearchService.search(snapshot: snapshot, query: query).options).sorted(), [1752, 2012, 2060])
    }

    func testDepartureAndReturnTimeWindows() {
        let snapshot = makeFullSearchSnapshot()
        var query = makeQuery()
        query.outboundWindow = TimeWindow(earliestMinutes: 6 * 60 + 45, latestMinutes: 6 * 60 + 45)
        let outboundAt645 = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(outboundAt645.outboundLegsCount, 3, "Счётчик показывает все доступные плечи до фильтра времени")
        // Окно оставляет прямое плечо и плечо через Жлобин.
        XCTAssertEqual(cents(outboundAt645.options), [1752, 2012, 2110, 2370])

        query = makeQuery()
        query.returnWindow = TimeWindow(earliestMinutes: 19 * 60)
        let noReturns = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(noReturns.inboundLegsCount, 2)
        XCTAssertTrue(noReturns.options.isEmpty)
        XCTAssertTrue(noReturns.notes.contains { $0.contains("не прошли фильтры") })

        query = makeQuery()
        query.returnWindow = TimeWindow(earliestMinutes: 18 * 60 + 40, latestMinutes: 18 * 60 + 40)
        XCTAssertEqual(RouteSearchService.search(snapshot: snapshot, query: query).options.count, 6)
    }

    // MARK: - Типы поездов и подтверждённые места

    func testAllowedTrainTypesFilterSegments() {
        let snapshot = makeFullSearchSnapshot()
        var query = makeQuery()
        query.allowedTrainTypes = [.interregionalEconomy]
        let interregional = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(interregional.outboundLegsCount, 1)
        XCTAssertEqual(interregional.inboundLegsCount, 1)
        XCTAssertEqual(cents(interregional.options), [1752])

        query = makeQuery()
        query.allowedTrainTypes = [.regionalEconomy]
        let regional = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(regional.outboundLegsCount, 2, "Только составные плечи через Жлобин и Калинковичи")
        XCTAssertEqual(regional.inboundLegsCount, 1, "Только обратное плечо через Жлобин")
        XCTAssertEqual(cents(regional.options), [2320, 2370])
    }

    func testConfirmedSeatsOnlyRequiresConfirmedSeatsOnEveryUsedSegment() {
        var snapshot = makeFullSearchSnapshot()
        var query = makeQuery()
        query.confirmedSeatsOnly = true

        let none = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(none.outboundLegsCount, 0)
        XCTAssertEqual(none.inboundLegsCount, 0)
        XCTAssertTrue(none.options.isEmpty)

        query.transferHub = .directOnly
        if let index = snapshot.segments.firstIndex(where: { $0.id == "2026-12-29-642-svetlogorsk-gomel" }) {
            snapshot.segments[index].fares = [FareOption(name: "Полный", price: 8.42, seats: 5, seatsKnown: true, currency: "BYN")]
        } else {
            XCTFail("Не найден прямой сегмент туда")
        }
        let outboundOnly = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(outboundOnly.outboundLegsCount, 1)
        XCTAssertEqual(outboundOnly.inboundLegsCount, 0)
        XCTAssertTrue(outboundOnly.options.isEmpty)

        if let index = snapshot.segments.firstIndex(where: { $0.id == "2026-12-30-603-gomel-svetlogorsk" }) {
            snapshot.segments[index].fares = [FareOption(name: "Полный", price: 9.10, seats: 3, seatsKnown: true, currency: "BYN")]
        } else {
            XCTFail("Не найден прямой обратный сегмент")
        }
        let both = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(both.options.count, 1)
        XCTAssertEqual(cents(both.options), [1752])
        XCTAssertTrue(both.options.first?.hasConfirmedSeatsForAllSegments ?? false)

        // Составное плечо через Жлобин использует другие сегменты без подтверждённых мест.
        query.transferHub = .zhlobin
        let transfer = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(transfer.outboundLegsCount, 0)
        XCTAssertTrue(transfer.options.isEmpty)
    }

    func testSegmentsWithoutSaleOrPriceAreExcluded() {
        let segments: [TrainSegment] = [
            makeSegment(id: "2026-12-29-642-svetlogorsk-gomel", number: "642", from: "svetlogorsk", to: "gomel", dayKey: "2026-12-29", departureHour: 6, departureMinute: 45, durationMinutes: 65, price: 8.42),
            makeSegment(id: "2026-12-29-643-svetlogorsk-gomel", number: "643", from: "svetlogorsk", to: "gomel", dayKey: "2026-12-29", departureHour: 8, departureMinute: 0, durationMinutes: 65, price: 1.00, ticketSalesAllowed: false),
            makeSegment(id: "2026-12-29-644-svetlogorsk-gomel", number: "644", from: "svetlogorsk", to: "gomel", dayKey: "2026-12-29", departureHour: 9, departureMinute: 0, durationMinutes: 65, price: nil),
            makeSegment(id: "2026-12-29-645-svetlogorsk-gomel", number: "645", from: "svetlogorsk", to: "gomel", dayKey: "2026-12-29", departureHour: 10, departureMinute: 0, durationMinutes: 65, price: 2.00),
            makeSegment(id: "2026-12-30-603-gomel-svetlogorsk", number: "603", from: "gomel", to: "svetlogorsk", dayKey: "2026-12-30", departureHour: 18, departureMinute: 40, durationMinutes: 200, price: 9.10)
        ]
        var snapshot = makeSnapshot(segments: segments)
        // Поезд №645: продажа разрешена, но подтверждённых мест нет (0) → вариант недоступен.
        if let index = snapshot.segments.firstIndex(where: { $0.id == "2026-12-29-645-svetlogorsk-gomel" }) {
            snapshot.segments[index].fares = [FareOption(name: "Сидячий", price: 2.00, seats: 0, seatsKnown: true, currency: "BYN")]
        }
        var query = makeQuery()
        query.transferHub = .directOnly

        let result = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(result.outboundLegsCount, 1, "Из четырёх прямых поездов доступен только №642")
        XCTAssertEqual(result.inboundLegsCount, 1)
        XCTAssertEqual(result.options.count, 1)
        XCTAssertEqual(result.options.first?.outbound.first?.trainNumber, "642")

        // Подтверждённые места > 0 делают обратный сегмент доступным.
        if let index = snapshot.segments.firstIndex(where: { $0.id == "2026-12-30-603-gomel-svetlogorsk" }) {
            snapshot.segments[index].fares = [FareOption(name: "Сидячий", price: 9.10, seats: 4, seatsKnown: true, currency: "BYN")]
        }
        XCTAssertEqual(cents(RouteSearchService.search(snapshot: snapshot, query: query).options), [1752])

        // Сегмент с подтверждённым нулём мест исключается.
        if let index = snapshot.segments.firstIndex(where: { $0.id == "2026-12-29-642-svetlogorsk-gomel" }) {
            snapshot.segments[index].fares = [FareOption(name: "Сидячий", price: 8.42, seats: 0, seatsKnown: true, currency: "BYN")]
        }
        XCTAssertTrue(RouteSearchService.search(snapshot: snapshot, query: query).options.isEmpty)
    }

    func testEmptySnapshotReturnsNoOptionsWithExplanations() {
        let result = RouteSearchService.search(snapshot: makeSnapshot(segments: []), query: makeQuery())
        XCTAssertTrue(result.options.isEmpty)
        XCTAssertTrue(result.isEmpty)
        XCTAssertEqual(result.outboundLegsCount, 0)
        XCTAssertEqual(result.inboundLegsCount, 0)
        XCTAssertEqual(result.notes.count, 2)
        XCTAssertTrue(result.notes.contains { $0.contains("туда") })
        XCTAssertTrue(result.notes.contains { $0.contains("обратных поездов") })
    }
}

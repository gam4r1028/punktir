import XCTest
@testable import Punktir

final class RouteSearchServiceTests: XCTestCase {
    // MARK: - Плечи и выбор узла пересадки

    func testDirectOnlyBuildsSingleRoundTripOption() throws {
        var query = makeQuery()
        query.transferHub = .directOnly
        let result = RouteSearchService.search(snapshot: makeFullSearchSnapshot(), query: query)

        XCTAssertEqual(result.outboundLegsCount, 1)
        XCTAssertEqual(result.inboundLegsCount, 1)
        XCTAssertEqual(result.options.count, 1)
        XCTAssertTrue(result.notes.isEmpty)

        let option = try XCTUnwrap(result.options.first)
        XCTAssertEqual(option.id, "2026-12-29-642-svetlogorsk-gomel||2026-12-30-603-gomel-svetlogorsk")
        XCTAssertEqual(option.originStationID, "svetlogorsk")
        XCTAssertEqual(option.destinationStationID, "gomel")
        XCTAssertEqual(option.outbound.count, 1)
        XCTAssertEqual(option.inbound.count, 1)
        XCTAssertEqual(option.outbound.map(\.trainNumber), ["642"])
        XCTAssertEqual(option.inbound.map(\.trainNumber), ["603"])
        XCTAssertEqual(try XCTUnwrap(option.pricedTotal), 17.52, accuracy: 0.0001)
        XCTAssertEqual(option.totalPrice, 17.52, accuracy: 0.0001)
        XCTAssertEqual(option.cityStayMinutes, 2090)
        XCTAssertEqual(option.outboundTravelMinutes, 65)
        XCTAssertEqual(option.returnTravelMinutes, 200)
        XCTAssertEqual(option.totalTravelMinutes, 265)
        XCTAssertEqual(option.transferCount, 0)
        XCTAssertNil(option.minimumLayoverMinutes)
        XCTAssertNil(option.outboundTransferMinutes)
        XCTAssertNil(option.inboundTransferMinutes)
        XCTAssertNil(option.outboundTransferStationID)
        XCTAssertNil(option.inboundTransferStationID)
        XCTAssertTrue(option.transferStationIDs.isEmpty)
        XCTAssertEqual(option.transferRisk(minimumMinutes: 20), .comfortable)
        XCTAssertEqual(option.transferRisk(minimumMinutes: 180), .comfortable)
        XCTAssertEqual(option.dataStatus, .manual)
        XCTAssertEqual(option.dataMethods, [.bundled])
        XCTAssertNil(option.note)
        XCTAssertNil(option.previousPrice)
    }

    func testZhlobinHubBuildsOnlyConnectingLegs() throws {
        var query = makeQuery()
        query.transferHub = .zhlobin
        let result = RouteSearchService.search(snapshot: makeFullSearchSnapshot(), query: query)

        XCTAssertEqual(result.outboundLegsCount, 1)
        XCTAssertEqual(result.inboundLegsCount, 1)
        XCTAssertEqual(result.options.count, 1)
        let option = try XCTUnwrap(result.options.first)
        XCTAssertEqual(option.outbound.map(\.trainNumber), ["642", "604"])
        XCTAssertEqual(option.inbound.map(\.trainNumber), ["603", "641"])
        XCTAssertEqual(try XCTUnwrap(option.pricedTotal), 23.70, accuracy: 0.0001)
        XCTAssertEqual(option.transferCount, 2)
        XCTAssertEqual(option.outboundTransferStationID, "zhlobin")
        XCTAssertEqual(option.inboundTransferStationID, "zhlobin")
        XCTAssertEqual(option.transferStationIDs, ["zhlobin", "zhlobin"])
        XCTAssertEqual(option.outboundTransferMinutes, 40)
        XCTAssertEqual(option.inboundTransferMinutes, 30)
        XCTAssertEqual(option.minimumLayoverMinutes, 30)
        XCTAssertEqual(option.transferRisk(minimumMinutes: 20), .comfortable)
        XCTAssertEqual(option.transferRisk(minimumMinutes: 30), .comfortable)
        XCTAssertEqual(option.transferRisk(minimumMinutes: 31), .tight)
        XCTAssertEqual(option.transferRisk(minimumMinutes: 40), .tight)
        XCTAssertEqual(option.totalTravelMinutes, 540)
        XCTAssertEqual(option.cityStayMinutes, 1890)
    }

    func testKalinkovichiHubHasNoInboundLegsAndExplainsWhy() {
        var query = makeQuery()
        query.transferHub = .kalinkovichi
        let result = RouteSearchService.search(snapshot: makeFullSearchSnapshot(), query: query)

        XCTAssertEqual(result.outboundLegsCount, 1)
        XCTAssertEqual(result.inboundLegsCount, 0)
        XCTAssertTrue(result.options.isEmpty)
        XCTAssertTrue(result.isEmpty)
        XCTAssertEqual(result.notes.count, 1)
        XCTAssertTrue(result.notes[0].contains("обратных поездов"))
    }

    func testAnyHubCombinesDirectAndBothTransferHubs() {
        let result = RouteSearchService.search(snapshot: makeFullSearchSnapshot(), query: makeQuery())
        XCTAssertEqual(result.outboundLegsCount, 3, "Прямой, через Жлобин и через Калинковичи")
        XCTAssertEqual(result.inboundLegsCount, 2, "Прямой и через Жлобин")
        XCTAssertEqual(result.options.count, 6)
        XCTAssertTrue(result.notes.isEmpty)
        // Рекомендуемый порядок: сначала без пересадок, затем 1 пересадка (дешевле раньше), затем 2 пересадки.
        XCTAssertEqual(cents(result.options), [1752, 2060, 2110, 2012, 2320, 2370])
        XCTAssertEqual(result.options[0].transferCount, 0)
        XCTAssertEqual(result.options[1].outbound.first?.trainNumber, "650")
        XCTAssertEqual(result.options[1].inbound.first?.trainNumber, "603")
        XCTAssertEqual(result.options[2].outbound.first?.trainNumber, "642")
        XCTAssertEqual(result.options[2].inbound.count, 1)
        XCTAssertEqual(result.options[3].outbound.count, 1)
        XCTAssertEqual(result.options[3].inbound.count, 2)
        XCTAssertTrue(result.options.allSatisfy { $0.dataStatus == .manual })
        XCTAssertEqual(Set(result.options.map(\.id)).count, 6, "Идентификаторы вариантов уникальны")
    }

    // MARK: - Сортировки

    func testSortingModes() {
        let options = RouteSearchService.search(snapshot: makeFullSearchSnapshot(), query: makeQuery()).options
        XCTAssertEqual(options.count, 6)

        let cheapest = RouteSearchService.sorted(options, by: .cheapest, minTransferMinutes: 20)
        XCTAssertEqual(cents(cheapest), [1752, 2012, 2060, 2110, 2320, 2370])

        let fastest = RouteSearchService.sorted(options, by: .fastest, minTransferMinutes: 20)
        XCTAssertEqual(cents(fastest), [1752, 2012, 2060, 2110, 2320, 2370])
        XCTAssertEqual(fastest.map(\.totalTravelMinutes), [265, 340, 440, 465, 515, 540])

        let maxCity = RouteSearchService.sorted(options, by: .maxCityTime, minTransferMinutes: 20)
        XCTAssertEqual(cents(maxCity), [1752, 2012, 2060, 2320, 2110, 2370])
        XCTAssertEqual(maxCity.map(\.cityStayMinutes), [2090, 2090, 1900, 1900, 1890, 1890])

        let earlyHome = RouteSearchService.sorted(options, by: .earlyHome, minTransferMinutes: 20)
        XCTAssertEqual(cents(earlyHome), [1752, 2060, 2110, 2012, 2320, 2370])
        XCTAssertEqual(earlyHome.map(\.returnArrival), [
            TestTime.minsk("2026-12-30", 22, 0),
            TestTime.minsk("2026-12-30", 22, 0),
            TestTime.minsk("2026-12-30", 22, 0),
            TestTime.minsk("2026-12-30", 23, 15),
            TestTime.minsk("2026-12-30", 23, 15),
            TestTime.minsk("2026-12-30", 23, 15)
        ])

        let minTransfers = RouteSearchService.sorted(options, by: .minTransfers, minTransferMinutes: 20)
        XCTAssertEqual(cents(minTransfers), [1752, 2060, 2110, 2012, 2320, 2370])

        let recommended = RouteSearchService.sorted(options, by: .recommended, minTransferMinutes: 20)
        XCTAssertEqual(cents(recommended), [1752, 2060, 2110, 2012, 2320, 2370])
    }

    func testRecommendedPutsComfortableTransfersBeforeTightOnes() {
        let options = RouteSearchService.search(snapshot: makeFullSearchSnapshot(), query: makeQuery()).options
        // При требовании 35 минут пересадки 30-минутные стыковки считаются короткими.
        let recommended = RouteSearchService.sorted(options, by: .recommended, minTransferMinutes: 35)
        XCTAssertEqual(cents(recommended), [1752, 2060, 2110, 2012, 2320, 2370])
        XCTAssertEqual(recommended[2].transferRisk(minimumMinutes: 35), .comfortable)
        XCTAssertEqual(recommended[3].transferRisk(minimumMinutes: 35), .tight)
    }

    // MARK: - Модель варианта маршрута

    func testRouteOptionMetricsAndHonestDataStatus() {
        let transfer = makeTransferRoute()
        XCTAssertEqual(transfer.allSegments.count, 4)
        XCTAssertEqual(transfer.outboundDeparture, TestTime.minsk("2026-12-29", 6, 45))
        XCTAssertEqual(transfer.outboundArrival, TestTime.minsk("2026-12-29", 11, 10))
        XCTAssertEqual(transfer.returnDeparture, TestTime.minsk("2026-12-30", 18, 40))
        XCTAssertEqual(transfer.returnArrival, TestTime.minsk("2026-12-30", 23, 15))
        XCTAssertEqual(transfer.transferCount, 2)
        XCTAssertEqual(transfer.outboundTravelMinutes, 265)
        XCTAssertEqual(transfer.returnTravelMinutes, 275)
        XCTAssertEqual(transfer.totalTravelMinutes, 540)
        XCTAssertEqual(transfer.cityStayMinutes, 1890)
        XCTAssertEqual(try XCTUnwrap(transfer.pricedTotal), 23.70, accuracy: 0.0001)
        XCTAssertEqual(transfer.dataStatus, .manual)
        XCTAssertFalse(transfer.hasConfirmedSeatsForAllSegments)

        var mixed = makeDirectRoute()
        mixed.inbound[0].dataStatus = .live
        mixed.inbound[0].dataMethod = .web
        XCTAssertEqual(mixed.dataStatus, .cached, "Смесь ручного снимка и live не должна называться live")
        XCTAssertEqual(Set(mixed.dataMethods), [.bundled, .web])

        var allLive = makeDirectRoute(dataStatus: .live, dataMethod: .web)
        allLive.outbound[0].fetchedAt = TestTime.minsk("2026-12-28", 10, 0)
        allLive.inbound[0].fetchedAt = TestTime.minsk("2026-12-28", 9, 0)
        XCTAssertEqual(allLive.dataStatus, .live)
        XCTAssertEqual(allLive.fetchedAt, TestTime.minsk("2026-12-28", 9, 0))
        XCTAssertTrue(allLive.allSegments.allSatisfy { $0.dataMethod == .web })

        var withError = makeDirectRoute(dataStatus: .live, dataMethod: .web)
        withError.outbound[0].dataStatus = .error
        XCTAssertEqual(withError.dataStatus, .error)

        var withUnavailable = makeDirectRoute(dataStatus: .live, dataMethod: .web)
        withUnavailable.inbound[0].dataStatus = .unavailable
        XCTAssertEqual(withUnavailable.dataStatus, .unavailable)

        var halfLive = makeDirectRoute(dataStatus: .live, dataMethod: .web)
        halfLive.outbound[0].dataStatus = .cached
        XCTAssertEqual(halfLive.dataStatus, .cached)
    }

    func testRouteOptionPricedTotalRequiresEverySegmentPrice() {
        var route = makeDirectRoute()
        XCTAssertEqual(try XCTUnwrap(route.pricedTotal), 17.52, accuracy: 0.0001)
        route.inbound[0].fares = []
        XCTAssertNil(route.pricedTotal)
        XCTAssertEqual(route.totalPrice, 0)
        route.inbound[0].fares = [FareOption(name: "Полный", price: 12.00, seats: nil, seatsKnown: false, currency: "BYN")]
        XCTAssertEqual(try XCTUnwrap(route.pricedTotal), 20.42, accuracy: 0.0001)
    }

    func testMakeIDJoinsAllSegmentIdentifiers() {
        let route = makeTransferRoute()
        XCTAssertEqual(
            RouteSearchService.makeID(outbound: route.outbound, inbound: route.inbound),
            "2026-12-29-642-svetlogorsk-zhlobin+2026-12-29-604-zhlobin-gomel||2026-12-30-603-gomel-zhlobin+2026-12-30-641-zhlobin-svetlogorsk"
        )
    }

    // MARK: - Запрос и время

    func testQueryDayKeysAndReturnDeadline() {
        var query = makeQuery()
        XCTAssertEqual(query.outboundDayKey, "2026-12-29")
        XCTAssertEqual(query.returnDayKey, "2026-12-30")
        XCTAssertNil(query.returnArrivalDeadline())

        query.returnArrivalDeadlineMinutesFromReturnDay = 22 * 60
        XCTAssertEqual(query.returnArrivalDeadline(), TestTime.minsk("2026-12-30", 22, 0))
        query.returnArrivalDeadlineMinutesFromReturnDay = 0
        XCTAssertEqual(query.returnArrivalDeadline(), TestTime.minsk("2026-12-30", 0, 0))
    }

    func testTimeWindowBoundariesAreInclusive() {
        let window = TimeWindow(earliestMinutes: 405, latestMinutes: 420)
        XCTAssertTrue(window.contains(TestTime.minsk("2026-12-29", 6, 45)))
        XCTAssertTrue(window.contains(TestTime.minsk("2026-12-29", 7, 0)))
        XCTAssertFalse(window.contains(TestTime.minsk("2026-12-29", 6, 44)))
        XCTAssertFalse(window.contains(TestTime.minsk("2026-12-29", 7, 1)))
        XCTAssertTrue(TimeWindow().contains(TestTime.minsk("2026-12-29", 23, 59)))
        XCTAssertTrue(TimeWindow(earliestMinutes: 405).contains(TestTime.minsk("2026-12-29", 23, 0)))
        XCTAssertFalse(TimeWindow(earliestMinutes: 405).contains(TestTime.minsk("2026-12-29", 0, 1)))
        XCTAssertTrue(TimeWindow(latestMinutes: 0).contains(TestTime.minsk("2026-12-29", 0, 0)))
        XCTAssertFalse(TimeWindow(latestMinutes: 0).contains(TestTime.minsk("2026-12-29", 0, 1)))
    }

    // MARK: - Сравнение снимков

    func testDiffReportsPriceAndScheduleChangesOnlyForKnownSegments() throws {
        let old = [
            makeSegment(id: "a", number: "642", from: "svetlogorsk", to: "gomel", dayKey: "2026-12-29", departureHour: 6, departureMinute: 45, durationMinutes: 65, price: 8.42),
            makeSegment(id: "b", number: "604", from: "zhlobin", to: "gomel", dayKey: "2026-12-29", departureHour: 8, departureMinute: 10, durationMinutes: 180, price: nil),
            makeSegment(id: "c", number: "603", from: "gomel", to: "svetlogorsk", dayKey: "2026-12-30", departureHour: 18, departureMinute: 40, durationMinutes: 200, price: 9.10)
        ]
        let new = [
            // Цена и время изменились.
            makeSegment(id: "a", number: "642", from: "svetlogorsk", to: "gomel", dayKey: "2026-12-29", departureHour: 6, departureMinute: 50, durationMinutes: 65, price: 9.00),
            // Появилась цена там, где её не было.
            makeSegment(id: "b", number: "604", from: "zhlobin", to: "gomel", dayKey: "2026-12-29", departureHour: 8, departureMinute: 10, durationMinutes: 180, price: 7.80),
            // Без изменений.
            makeSegment(id: "c", number: "603", from: "gomel", to: "svetlogorsk", dayKey: "2026-12-30", departureHour: 18, departureMinute: 40, durationMinutes: 200, price: 9.10),
            // Новый сегмент, которого не было в старом снимке.
            makeSegment(id: "d", number: "641", from: "zhlobin", to: "svetlogorsk", dayKey: "2026-12-30", departureHour: 22, departureMinute: 25, durationMinutes: 50, price: 4.10)
        ]

        let diff = RouteSearchService.diff(old: old, new: new)
        XCTAssertEqual(diff.scheduleChanges, 1)
        XCTAssertEqual(diff.priceChanges.count, 2)

        let bySegment = Dictionary(uniqueKeysWithValues: diff.priceChanges.map { ($0.segmentID, $0) })
        let a = try XCTUnwrap(bySegment["a"])
        XCTAssertEqual(a.trainNumber, "642")
        XCTAssertEqual(a.routeDescription, "svetlogorsk → gomel")
        XCTAssertEqual(try XCTUnwrap(a.oldPrice), 8.42, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(a.newPrice), 9.00, accuracy: 0.0001)

        let b = try XCTUnwrap(bySegment["b"])
        XCTAssertNil(b.oldPrice)
        XCTAssertEqual(try XCTUnwrap(b.newPrice), 7.80, accuracy: 0.0001)

        XCTAssertNil(bySegment["c"])
        XCTAssertNil(bySegment["d"])
    }

    func testDiffIsEmptyForIdenticalSnapshots() {
        let segments = makeFullSearchSnapshot().segments
        let diff = RouteSearchService.diff(old: segments, new: segments)
        XCTAssertTrue(diff.priceChanges.isEmpty)
        XCTAssertEqual(diff.scheduleChanges, 0)
    }
}

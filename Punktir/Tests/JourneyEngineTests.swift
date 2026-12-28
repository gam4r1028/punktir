import XCTest
@testable import Punktir

final class JourneyEngineTests: XCTestCase {
    private let stations = makeCoreStations()

    private func makeTransferTrip(ticketPurchased: Bool = true) -> Trip {
        makeTrip(route: makeTransferRoute(), ticketPurchased: ticketPurchased, phase: .ticketsPurchased)
    }

    private func makeDirectTrip(ticketPurchased: Bool = true) -> Trip {
        makeTrip(route: makeDirectRoute(), ticketPurchased: ticketPurchased, phase: .ticketsPurchased)
    }

    // MARK: - Автоматическое определение этапа

    func testTransferRoutePhaseTimeline() {
        let trip = makeTransferTrip()
        let cases: [(String, Int, Int, Int, TripPhase)] = [
            ("2026-12-29", 5, 0, 0, .preparation),
            ("2026-12-29", 6, 44, 59, .preparation),
            ("2026-12-29", 6, 45, 0, .outbound),
            ("2026-12-29", 7, 0, 0, .outbound),
            ("2026-12-29", 7, 29, 59, .outbound),
            ("2026-12-29", 7, 30, 0, .transfer),
            ("2026-12-29", 8, 9, 59, .transfer),
            ("2026-12-29", 8, 10, 0, .outbound),
            ("2026-12-29", 9, 0, 0, .outbound),
            ("2026-12-29", 11, 10, 0, .arrival),
            ("2026-12-29", 11, 19, 59, .arrival),
            ("2026-12-29", 11, 20, 0, .inCity),
            ("2026-12-29", 23, 0, 0, .inCity),
            ("2026-12-30", 12, 0, 0, .inCity),
            ("2026-12-30", 17, 39, 59, .inCity),
            ("2026-12-30", 17, 40, 0, .returnPreparation),
            ("2026-12-30", 18, 39, 59, .returnPreparation),
            ("2026-12-30", 18, 40, 0, .returnTrip),
            ("2026-12-30", 21, 54, 59, .returnTrip),
            ("2026-12-30", 21, 55, 0, .returnTransfer),
            ("2026-12-30", 22, 24, 59, .returnTransfer),
            ("2026-12-30", 22, 25, 0, .returnTrip),
            ("2026-12-30", 23, 14, 59, .returnTrip),
            ("2026-12-30", 23, 15, 0, .completed),
            ("2026-12-31", 10, 0, 0, .completed)
        ]
        for item in cases {
            let now = TestTime.minsk(item.0, item.1, item.2, item.3)
            XCTAssertEqual(
                JourneyEngine.phase(for: trip, now: now),
                item.4,
                "Время \(item.0) \(item.1):\(item.2):\(item.3)"
            )
        }
    }

    func testDirectRoutePhaseTimeline() {
        let trip = makeDirectTrip()
        let cases: [(String, Int, Int, TripPhase)] = [
            ("2026-12-29", 6, 44, .preparation),
            ("2026-12-29", 6, 45, .outbound),
            ("2026-12-29", 7, 49, .outbound),
            ("2026-12-29", 7, 50, .arrival),
            ("2026-12-29", 7, 59, .arrival),
            ("2026-12-29", 8, 0, .inCity),
            ("2026-12-29", 23, 59, .inCity),
            ("2026-12-30", 17, 39, .inCity),
            ("2026-12-30", 17, 40, .returnPreparation),
            ("2026-12-30", 18, 39, .returnPreparation),
            ("2026-12-30", 18, 40, .returnTrip),
            ("2026-12-30", 21, 59, .returnTrip),
            ("2026-12-30", 22, 0, .completed)
        ]
        for item in cases {
            let now = TestTime.minsk(item.0, item.1, item.2)
            XCTAssertEqual(
                JourneyEngine.phase(for: trip, now: now),
                item.3,
                "Время \(item.0) \(item.1):\(item.2)"
            )
        }
    }

    func testPhaseIsNotDerivedWithoutTicketsOrRoute() {
        let unpurchased = makeTransferTrip(ticketPurchased: false)
        let moments = [
            TestTime.minsk("2026-12-29", 7, 0),
            TestTime.minsk("2026-12-29", 11, 15),
            TestTime.minsk("2026-12-30", 19, 0),
            TestTime.minsk("2026-12-30", 23, 30)
        ]
        for moment in moments {
            XCTAssertEqual(
                JourneyEngine.phase(for: unpurchased, now: moment),
                .ticketsPurchased,
                "Без подтверждённых билетов фазы планирования не меняются автоматически"
            )
        }

        let noRoute = makeTrip(phase: .planning)
        XCTAssertEqual(JourneyEngine.phase(for: noRoute, now: TestTime.minsk("2026-12-29", 7, 0)), .planning)

        var emptyRoute = makeTransferTrip()
        var route = makeTransferRoute()
        route.outbound = []
        emptyRoute.selectedRoute = route
        XCTAssertEqual(JourneyEngine.phase(for: emptyRoute, now: TestTime.minsk("2026-12-29", 7, 0)), .ticketsPurchased)

        var completed = makeTransferTrip()
        completed.phase = .completed
        XCTAssertEqual(
            JourneyEngine.phase(for: completed, now: TestTime.minsk("2026-12-29", 5, 0)),
            .completed,
            "Завершённая поездка не возвращается в прошлые этапы"
        )

        var returnedHome = makeTransferTrip()
        returnedHome.manual.returnedHomeAt = TestTime.minsk("2026-12-29", 12, 0)
        XCTAssertEqual(JourneyEngine.phase(for: returnedHome, now: TestTime.minsk("2026-12-29", 12, 1)), .completed)
    }

    // MARK: - Ручные отметки

    func testManualActionSequenceForTransferRoute() {
        var trip = makeTransferTrip()
        XCTAssertNil(trip.completedAt)

        let steps: [(JourneyAction, Date, TripPhase)] = [
            (.startOutbound, TestTime.minsk("2026-12-29", 6, 0), .outbound),
            (.confirmOutboundTransfer, TestTime.minsk("2026-12-29", 7, 35), .transfer),
            (.boardSecondOutbound, TestTime.minsk("2026-12-29", 8, 15), .outbound),
            (.arriveDestination, TestTime.minsk("2026-12-29", 11, 15), .arrival),
            (.startCity, TestTime.minsk("2026-12-29", 11, 16), .inCity),
            (.leaveForStation, TestTime.minsk("2026-12-30", 12, 0), .returnPreparation),
            (.boardReturn, TestTime.minsk("2026-12-30", 18, 0), .returnTrip),
            (.confirmReturnTransfer, TestTime.minsk("2026-12-30", 21, 58), .returnTransfer),
            (.boardSecondReturn, TestTime.minsk("2026-12-30", 22, 30), .returnTrip),
            (.arriveHome, TestTime.minsk("2026-12-30", 23, 20), .completed)
        ]

        for (index, step) in steps.enumerated() {
            let (action, now, expectedPhase) = step
            let phase = JourneyEngine.apply(action, to: &trip, now: now)
            XCTAssertEqual(phase, expectedPhase, "Шаг \(index): \(action.rawValue)")
            XCTAssertEqual(trip.phase, expectedPhase, "Шаг \(index): фаза поездки")
            XCTAssertEqual(trip.phaseChangedAt, now, "Шаг \(index): время смены фазы")
            if expectedPhase != .completed {
                XCTAssertNil(trip.completedAt, "Шаг \(index): completedAt появляется только в конце")
            }

            switch action {
            case .startOutbound:
                XCTAssertEqual(trip.manual.startedAt, now)
            case .confirmOutboundTransfer:
                XCTAssertEqual(trip.manual.confirmedStationID, "zhlobin")
                XCTAssertEqual(trip.manual.confirmedStationAt, now)
            case .boardSecondOutbound:
                XCTAssertEqual(trip.manual.boardedOutboundAt, now)
                XCTAssertNil(trip.manual.confirmedStationID)
                XCTAssertNil(trip.manual.confirmedStationAt)
            case .arriveDestination:
                XCTAssertEqual(trip.manual.arrivedDestinationAt, now)
                XCTAssertNil(trip.manual.confirmedStationID)
            case .startCity:
                XCTAssertEqual(trip.manual.cityStartedAt, now)
                XCTAssertEqual(trip.manual.arrivedDestinationAt, TestTime.minsk("2026-12-29", 11, 15))
            case .leaveForStation:
                XCTAssertEqual(trip.manual.cityEndedAt, now)
            case .boardReturn:
                XCTAssertEqual(trip.manual.returnStartedAt, now)
                XCTAssertNil(trip.manual.confirmedStationID)
            case .confirmReturnTransfer:
                XCTAssertEqual(trip.manual.confirmedStationID, "zhlobin")
                XCTAssertEqual(trip.manual.confirmedStationAt, now)
            case .boardSecondReturn:
                XCTAssertEqual(trip.manual.boardedReturnAt, now)
                XCTAssertNil(trip.manual.confirmedStationID)
            case .arriveHome:
                XCTAssertEqual(trip.manual.returnedHomeAt, now)
                XCTAssertEqual(trip.completedAt, now)
            }
        }
    }

    func testStartCitySetsArrivalIfItWasNotMarked() {
        var trip = makeTransferTrip()
        let now = TestTime.minsk("2026-12-29", 11, 30)
        let phase = JourneyEngine.apply(.startCity, to: &trip, now: now)
        XCTAssertEqual(phase, .inCity)
        XCTAssertEqual(trip.manual.cityStartedAt, now)
        XCTAssertEqual(trip.manual.arrivedDestinationAt, now)
        XCTAssertEqual(trip.completedAt, nil)
    }

    func testArriveHomeCompletesTripEvenAheadOfSchedule() {
        var trip = makeTransferTrip()
        let now = TestTime.minsk("2026-12-30", 20, 0)
        let phase = JourneyEngine.apply(.arriveHome, to: &trip, now: now)
        XCTAssertEqual(phase, .completed)
        XCTAssertEqual(trip.phase, .completed)
        XCTAssertEqual(trip.completedAt, now)
        XCTAssertEqual(trip.manual.returnedHomeAt, now)
        XCTAssertEqual(JourneyEngine.phase(for: trip, now: TestTime.minsk("2026-12-30", 20, 1)), .completed)
    }

    func testManualMarksDoNotAdvanceUnpurchasedTripOrTripWithoutRoute() {
        var unpurchased = makeTransferTrip(ticketPurchased: false)
        let markTime = TestTime.minsk("2026-12-28", 12, 0)
        let phase = JourneyEngine.apply(.startOutbound, to: &unpurchased, now: markTime)
        XCTAssertEqual(phase, .ticketsPurchased)
        XCTAssertEqual(unpurchased.phase, .ticketsPurchased)
        XCTAssertEqual(unpurchased.manual.startedAt, markTime)
        XCTAssertEqual(unpurchased.phaseChangedAt, TestTime.minsk("2026-12-20", 12, 0))
        XCTAssertNil(unpurchased.completedAt)

        var noRoute = makeTrip(phase: .planning)
        XCTAssertEqual(JourneyEngine.apply(.startOutbound, to: &noRoute, now: markTime), .planning)
        XCTAssertNil(noRoute.manual.startedAt)
        XCTAssertEqual(noRoute.phaseChangedAt, TestTime.minsk("2026-12-20", 12, 0))
    }

    // MARK: - Основное действие

    func testPrimaryActionForTransferRoute() {
        let trip = makeTransferTrip()
        XCTAssertNil(JourneyEngine.primaryAction(for: makeTransferTrip(ticketPurchased: false), phase: .preparation))
        XCTAssertNil(JourneyEngine.primaryAction(for: makeTrip(phase: .planning), phase: .preparation))

        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .preparation), .startOutbound)
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .outbound), .confirmOutboundTransfer)
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .transfer), .boardSecondOutbound)
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .arrival), .startCity)
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .inCity), .leaveForStation)
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .returnPreparation), .boardReturn)
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .returnTrip), .confirmReturnTransfer)
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .returnTransfer), .boardSecondReturn)
        XCTAssertNil(JourneyEngine.primaryAction(for: trip, phase: .planning))
        XCTAssertNil(JourneyEngine.primaryAction(for: trip, phase: .routeSelected))
        XCTAssertNil(JourneyEngine.primaryAction(for: trip, phase: .ticketsPurchased))
        XCTAssertNil(JourneyEngine.primaryAction(for: trip, phase: .completed))

        var boarded = trip
        boarded.manual.boardedOutboundAt = TestTime.minsk("2026-12-29", 8, 15)
        XCTAssertEqual(JourneyEngine.primaryAction(for: boarded, phase: .outbound), .arriveDestination)

        var boardedReturn = trip
        boardedReturn.manual.boardedReturnAt = TestTime.minsk("2026-12-30", 22, 30)
        XCTAssertEqual(JourneyEngine.primaryAction(for: boardedReturn, phase: .returnTrip), .arriveHome)
    }

    func testPrimaryActionForDirectRoute() {
        var trip = makeDirectTrip()
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .outbound), .arriveDestination)
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .returnTrip), .arriveHome)
        XCTAssertEqual(JourneyEngine.primaryAction(for: trip, phase: .inCity), .leaveForStation)
        trip.manual.boardedOutboundAt = TestTime.minsk("2026-12-29", 6, 50)
        XCTAssertEqual(
            JourneyEngine.primaryAction(for: trip, phase: .outbound),
            .arriveDestination,
            "У прямого маршрута нет второго поезда туда"
        )
    }

    // MARK: - Индекс активного сегмента и цепочка станций

    func testCurrentLegIndexForTransferRoute() {
        var trip = makeTransferTrip()
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .planning), 0)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .routeSelected), 0)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .ticketsPurchased), 0)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .preparation), 0)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .outbound), 0)

        trip.manual.boardedOutboundAt = TestTime.minsk("2026-12-29", 8, 15)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .outbound), 1)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .transfer), 1)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .arrival), 2)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .inCity), 2)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .returnPreparation), 2)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .returnTrip), 2)

        trip.manual.boardedReturnAt = TestTime.minsk("2026-12-30", 22, 30)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .returnTrip), 3)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .returnTransfer), 3)
        XCTAssertNil(JourneyEngine.currentLegIndex(for: trip, phase: .completed))
        XCTAssertNil(JourneyEngine.currentLegIndex(for: makeTrip(phase: .planning), phase: .outbound))
    }

    func testCurrentLegIndexForDirectRoute() {
        let trip = makeDirectTrip()
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .preparation), 0)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .outbound), 0)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .arrival), 1)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .inCity), 1)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .returnPreparation), 1)
        XCTAssertEqual(JourneyEngine.currentLegIndex(for: trip, phase: .returnTrip), 1)
        XCTAssertNil(JourneyEngine.currentLegIndex(for: trip, phase: .returnTransfer))
        XCTAssertNil(JourneyEngine.currentLegIndex(for: trip, phase: .completed))
    }

    func testRouteChainStationIDsDeduplicatesNeighbouringStations() {
        XCTAssertEqual(
            JourneyEngine.routeChainStationIDs(for: makeTransferRoute()),
            ["svetlogorsk", "zhlobin", "gomel", "zhlobin", "svetlogorsk"]
        )
        XCTAssertEqual(
            JourneyEngine.routeChainStationIDs(for: makeDirectRoute()),
            ["svetlogorsk", "gomel", "svetlogorsk"]
        )
    }

    // MARK: - Ближайшее событие

    func testNextEventForTransferRoute() {
        let trip = makeTransferTrip()
        let cases: [(String, Int, Int, String, Date, String, String)] = [
            ("2026-12-29", 5, 0, "Отправление из Светлогорск", TestTime.minsk("2026-12-29", 6, 45), "Поезд №642", "tram.fill"),
            ("2026-12-29", 6, 45, "Пересадка в Жлобин", TestTime.minsk("2026-12-29", 7, 30), "Прибытие поезда №642", "arrow.triangle.swap"),
            ("2026-12-29", 7, 31, "Следующий поезд из Жлобин", TestTime.minsk("2026-12-29", 8, 10), "№604 до Гомель", "tram.fill"),
            ("2026-12-29", 8, 10, "Прибытие в Гомель", TestTime.minsk("2026-12-29", 11, 10), "Поезд №604", "mappin.and.ellipse"),
            ("2026-12-29", 11, 10, "Можно выходить в город", TestTime.minsk("2026-12-29", 11, 20), "Поездка в городе", "building.2.fill"),
            ("2026-12-29", 11, 20, "Пора на вокзал", TestTime.minsk("2026-12-30", 17, 40), "Обратный поезд №603 в 18:40", "clock.badge.exclamationmark.fill"),
            ("2026-12-30", 17, 40, "Обратный поезд", TestTime.minsk("2026-12-30", 18, 40), "№603 из Гомель", "tram.fill"),
            ("2026-12-30", 18, 40, "Пересадка в Жлобин", TestTime.minsk("2026-12-30", 21, 55), "Прибытие поезда №603", "arrow.triangle.swap"),
            ("2026-12-30", 22, 0, "Следующий поезд из Жлобин", TestTime.minsk("2026-12-30", 22, 25), "№641 до Светлогорск", "tram.fill"),
            ("2026-12-30", 22, 25, "Прибытие домой", TestTime.minsk("2026-12-30", 23, 15), "Поезд №641", "house.fill")
        ]
        for item in cases {
            let now = TestTime.minsk(item.0, item.1, item.2)
            let label = "Время \(item.0) \(item.1):\(item.2)"
            let event = JourneyEngine.nextEvent(for: trip, stations: stations, now: now)
            XCTAssertEqual(event?.title, item.3, label)
            XCTAssertEqual(event?.date, item.4, label)
            XCTAssertEqual(event?.subtitle, item.5, label)
            XCTAssertEqual(event?.icon, item.6, label)
        }
        XCTAssertNil(JourneyEngine.nextEvent(for: trip, stations: stations, now: TestTime.minsk("2026-12-30", 23, 15)))
        XCTAssertNil(JourneyEngine.nextEvent(for: trip, stations: stations, now: TestTime.minsk("2027-01-05", 12, 0)))
    }

    func testNextEventForDirectRoute() {
        let trip = makeDirectTrip()

        let departure = JourneyEngine.nextEvent(for: trip, stations: stations, now: TestTime.minsk("2026-12-29", 5, 0))
        XCTAssertEqual(departure?.title, "Отправление из Светлогорск")
        XCTAssertEqual(departure?.date, TestTime.minsk("2026-12-29", 6, 45))
        XCTAssertEqual(departure?.subtitle, "Поезд №642")

        let arrival = JourneyEngine.nextEvent(for: trip, stations: stations, now: TestTime.minsk("2026-12-29", 7, 0))
        XCTAssertEqual(arrival?.title, "Прибытие в Гомель")
        XCTAssertEqual(arrival?.date, TestTime.minsk("2026-12-29", 7, 50))
        XCTAssertEqual(arrival?.subtitle, "Поезд №642")
        XCTAssertEqual(arrival?.icon, "mappin.and.ellipse")

        let city = JourneyEngine.nextEvent(for: trip, stations: stations, now: TestTime.minsk("2026-12-29", 7, 50))
        XCTAssertEqual(city?.title, "Можно выходить в город")
        XCTAssertEqual(city?.date, TestTime.minsk("2026-12-29", 8, 0))

        let station = JourneyEngine.nextEvent(for: trip, stations: stations, now: TestTime.minsk("2026-12-29", 9, 0))
        XCTAssertEqual(station?.title, "Пора на вокзал")
        XCTAssertEqual(station?.date, TestTime.minsk("2026-12-30", 17, 40))
        XCTAssertEqual(station?.subtitle, "Обратный поезд №603 в 18:40")

        let back = JourneyEngine.nextEvent(for: trip, stations: stations, now: TestTime.minsk("2026-12-30", 18, 0))
        XCTAssertEqual(back?.title, "Обратный поезд")
        XCTAssertEqual(back?.date, TestTime.minsk("2026-12-30", 18, 40))
        XCTAssertEqual(back?.subtitle, "№603 из Гомель")

        let home = JourneyEngine.nextEvent(for: trip, stations: stations, now: TestTime.minsk("2026-12-30", 18, 40))
        XCTAssertEqual(home?.title, "Прибытие домой")
        XCTAssertEqual(home?.date, TestTime.minsk("2026-12-30", 22, 0))
        XCTAssertEqual(home?.subtitle, "Поезд №603")
        XCTAssertEqual(home?.icon, "house.fill")

        XCTAssertNil(JourneyEngine.nextEvent(for: trip, stations: stations, now: TestTime.minsk("2026-12-30", 22, 0)))
    }

    func testNextEventRespectsPhaseAndMissingData() {
        let trip = makeTransferTrip()
        // Явно переданная завершённая фаза скрывает ближайшие события, даже если время ещё не пришло.
        XCTAssertNil(JourneyEngine.nextEvent(for: trip, stations: stations, phase: .completed, now: TestTime.minsk("2026-12-29", 5, 0)))
        XCTAssertNil(JourneyEngine.nextEvent(for: makeTrip(phase: .planning), stations: stations, now: TestTime.minsk("2026-12-29", 5, 0)))

        // Без справочника станций используются идентификаторы, а не выдуманные названия.
        let fallback = JourneyEngine.nextEvent(for: trip, stations: [], now: TestTime.minsk("2026-12-29", 5, 0))
        XCTAssertEqual(fallback?.title, "Отправление из svetlogorsk")
        XCTAssertEqual(fallback?.subtitle, "Поезд №642")
    }
}

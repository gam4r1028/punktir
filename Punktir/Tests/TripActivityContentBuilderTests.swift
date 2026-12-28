import XCTest
import Foundation
@testable import Punktir

final class TripActivityContentBuilderTests: XCTestCase {
    private let stations = makeCoreStations()

    private func makeContent(
        trip: Trip,
        phase: TripPhase? = nil,
        now: Date,
        gpsText: String = "GPS не активен"
    ) -> TripActivityAttributes.ContentState {
        TripActivityContentBuilder.content(
            for: trip,
            stations: stations,
            phase: phase,
            now: now,
            gpsText: gpsText
        )
    }

    /// Прямой маршрут, у которого оба плеча помечены как live.
    private func makeLiveDirectRoute() -> RouteOption {
        makeDirectRoute(dataStatus: .live, dataMethod: .web)
    }

    /// Маршрут, где live только первое плечо: итоговый статус не может быть live.
    private func makeMixedRoute() -> RouteOption {
        let liveOutbound = makeSegment(
            id: "2026-12-29-642-svetlogorsk-gomel-live",
            number: "642",
            from: "svetlogorsk",
            to: "gomel",
            dayKey: "2026-12-29",
            departureHour: 6,
            departureMinute: 45,
            durationMinutes: 65,
            price: 8.42,
            dataStatus: .live,
            dataMethod: .web,
            fetchedAt: TestTime.minsk("2026-12-28", 11, 0),
            sourceURL: "https://pass.rw.by/"
        )
        let manualInbound = makeSegment(
            id: "2026-12-30-603-gomel-svetlogorsk-manual",
            number: "603",
            from: "gomel",
            to: "svetlogorsk",
            dayKey: "2026-12-30",
            departureHour: 18,
            departureMinute: 40,
            durationMinutes: 200,
            price: 9.10,
            dataStatus: .manual,
            dataMethod: .bundled
        )
        return RouteOption(
            id: "mixed-round-trip",
            outbound: [liveOutbound],
            inbound: [manualInbound],
            originStationID: "svetlogorsk",
            destinationStationID: "gomel",
            note: nil,
            previousPrice: nil
        )
    }

    // MARK: - Атрибуты

    func testAttributesUseShortStationNamesAndTripIdentity() {
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation)
        let customStations = [
            makeStation(id: "svetlogorsk", shortName: "Светлогорск-на-Березине"),
            makeStation(id: "gomel", shortName: "Гомель-Пасс.")
        ]

        let attributes = TripActivityContentBuilder.attributes(for: trip, stations: customStations)
        XCTAssertEqual(attributes.tripID, trip.id.uuidString)
        XCTAssertEqual(attributes.tripTitle, "Светлогорск — Гомель")
        XCTAssertEqual(attributes.originName, "Светлогорск-на-Березине", "Берётся короткое имя станции")
        XCTAssertEqual(attributes.destinationName, "Гомель-Пасс.")
        XCTAssertEqual(attributes.outboundDate, trip.outboundDate)
        XCTAssertEqual(attributes.returnDate, trip.returnDate)

        let full = TripActivityContentBuilder.attributes(for: trip, stations: stations)
        XCTAssertEqual(full.originName, "Светлогорск")
        XCTAssertEqual(full.destinationName, "Гомель")
    }

    func testAttributesFallBackToNeutralNamesWhenStationsMissing() {
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation)
        let attributes = TripActivityContentBuilder.attributes(for: trip, stations: [])
        XCTAssertEqual(attributes.originName, "Отправление")
        XCTAssertEqual(attributes.destinationName, "Назначение")
        XCTAssertEqual(attributes.tripID, trip.id.uuidString)
        XCTAssertEqual(attributes.tripTitle, trip.title)

        let unrelated = [makeStation(id: "bobruisk", shortName: "Бобруйск")]
        let other = TripActivityContentBuilder.attributes(for: trip, stations: unrelated)
        XCTAssertEqual(other.originName, "Отправление")
        XCTAssertEqual(other.destinationName, "Назначение")
    }

    // MARK: - Сопровождение

    func testShouldAccompanyRequiresPurchasedTicketAndAccompaniedPhase() {
        let accompanied: Set<TripPhase> = [
            .preparation, .outbound, .transfer, .arrival,
            .inCity, .returnPreparation, .returnTrip, .returnTransfer
        ]
        for phase in TripPhase.allCases {
            let purchased = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: phase)
            XCTAssertEqual(
                TripActivityContentBuilder.shouldAccompany(purchased),
                accompanied.contains(phase),
                "Купленные билеты, фаза \(phase.rawValue)"
            )

            let notPurchased = makeTrip(route: makeDirectRoute(), ticketPurchased: false, phase: phase)
            XCTAssertFalse(
                TripActivityContentBuilder.shouldAccompany(notPurchased),
                "Без купленных билетов сопровождение не запускается: \(phase.rawValue)"
            )
        }

        // Без маршрута, но с билетами и фазой сопровождения поведение зависит только от фазы.
        let noRoute = makeTrip(route: nil, ticketPurchased: true, phase: .outbound)
        XCTAssertTrue(TripActivityContentBuilder.shouldAccompany(noRoute))
    }

    // MARK: - Устаревание и честность источника

    func testStaleDateDependsOnRouteDataStatus() {
        let now = TestTime.minsk("2026-12-28", 12, 0)
        let manualTrip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation)
        XCTAssertEqual(
            TripActivityContentBuilder.staleDate(for: manualTrip, now: now),
            now.addingTimeInterval(60 * 60),
            "Ручной снимок устаревает через час"
        )

        let liveTrip = makeTrip(route: makeLiveDirectRoute(), ticketPurchased: true, phase: .preparation)
        XCTAssertEqual(
            TripActivityContentBuilder.staleDate(for: liveTrip, now: now),
            now.addingTimeInterval(20 * 60),
            "Live-данные устаревают быстрее"
        )

        let mixedTrip = makeTrip(route: makeMixedRoute(), ticketPurchased: true, phase: .preparation)
        XCTAssertEqual(
            TripActivityContentBuilder.staleDate(for: mixedTrip, now: now),
            now.addingTimeInterval(60 * 60),
            "Частично live-маршрут не считается live"
        )

        let noRoute = makeTrip(route: nil, ticketPurchased: false, phase: .planning)
        XCTAssertEqual(
            TripActivityContentBuilder.staleDate(for: noRoute, now: now),
            now.addingTimeInterval(60 * 60)
        )
    }

    func testIsLiveDataIsTrueOnlyForFullyLiveRoute() {
        let now = TestTime.minsk("2026-12-28", 12, 0)

        let live = makeContent(
            trip: makeTrip(route: makeLiveDirectRoute(), ticketPurchased: true, phase: .preparation),
            now: now
        )
        XCTAssertTrue(live.isLiveData)

        let manual = makeContent(
            trip: makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation),
            now: now
        )
        XCTAssertFalse(manual.isLiveData, "Ручной снимок не может отображаться как live")

        let mixed = makeContent(
            trip: makeTrip(route: makeMixedRoute(), ticketPurchased: true, phase: .preparation),
            now: now
        )
        XCTAssertFalse(mixed.isLiveData, "Один ручной сегмент делает весь маршрут не-live")

        let noRoute = makeContent(
            trip: makeTrip(route: nil, ticketPurchased: false, phase: .planning),
            now: now
        )
        XCTAssertFalse(noRoute.isLiveData)
    }

    // MARK: - Подготовка (прямой маршрут)

    func testPreparationContentForDirectRoute() {
        let now = TestTime.minsk("2026-12-28", 12, 0)
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation)

        let state = makeContent(trip: trip, now: now, gpsText: "GPS: ожидание")

        XCTAssertEqual(state.phaseRaw, "preparation")
        XCTAssertEqual(state.phaseTitle, "Подготовка")
        XCTAssertEqual(state.phaseSymbol, "backpack.fill")
        XCTAssertEqual(state.statusLine, TripPhase.preparation.explanatoryText)
        XCTAssertEqual(state.routeSummary, "№642 · 06:45–22:00")
        XCTAssertEqual(state.legLabel, "Туда · поезд №642")
        XCTAssertEqual(state.countdownTitle, "До отправления")
        XCTAssertEqual(state.nextStopName, "Отправление из Светлогорск")
        let departure = TestTime.minsk("2026-12-29", 6, 45)
        XCTAssertEqual(state.nextStopTime, departure)
        XCTAssertEqual(state.countdownDate, departure)
        XCTAssertEqual(state.progress, 0, accuracy: 1e-9, "До отправления прогресс равен нулю")
        XCTAssertFalse(state.isLiveData)
        XCTAssertEqual(state.gpsStateText, "GPS: ожидание")
        XCTAssertEqual(state.updatedAt, now)
        XCTAssertEqual(state.returnDate, TestTime.minsk("2026-12-30", 18, 40))
    }

    func testDefaultGPSLineAndUpdatedAtFollowNow() {
        let now = TestTime.minsk("2026-12-28", 12, 0)
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation)
        let state = makeContent(trip: trip, now: now)
        XCTAssertEqual(state.gpsStateText, "GPS не активен")
        XCTAssertEqual(state.updatedAt, now)
    }

    // MARK: - Фазы маршрута без пересадок

    func testTransferPhaseForDirectRouteUsesOutboundLegAndDepartureEvent() {
        let now = TestTime.minsk("2026-12-29", 6, 30)
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .outbound)

        let state = makeContent(trip: trip, now: now)
        XCTAssertEqual(state.phaseTitle, "В пути туда")
        XCTAssertEqual(state.legLabel, "Туда · поезд №642")
        XCTAssertEqual(state.countdownTitle, "До следующей станции")
        XCTAssertEqual(state.nextStopName, "Отправление из Светлогорск", "До отправления ближайшее событие — отправление")
        XCTAssertEqual(state.nextStopTime, TestTime.minsk("2026-12-29", 6, 45))
        XCTAssertEqual(state.progress, 0, accuracy: 1e-9)
    }

    func testOutboundAfterDepartureShowsArrivalEvent() {
        let now = TestTime.minsk("2026-12-29", 7, 0)
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .outbound)

        let state = makeContent(trip: trip, now: now)
        XCTAssertEqual(state.legLabel, "Туда · поезд №642")
        XCTAssertEqual(state.countdownTitle, "До следующей станции")
        XCTAssertEqual(state.nextStopName, "Прибытие в Гомель")
        XCTAssertEqual(state.nextStopTime, TestTime.minsk("2026-12-29", 7, 50))
        XCTAssertEqual(state.countdownDate, TestTime.minsk("2026-12-29", 7, 50))
        // 07:00 − 06:45 = 15 мин = 900 с из 141 300 с.
        XCTAssertEqual(state.progress, 900.0 / 141_300.0, accuracy: 1e-9)
    }

    func testArrivalPhaseUsesReturnLegLabelAndCityGraceEvent() {
        let now = TestTime.minsk("2026-12-29", 7, 55)
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .arrival)

        let state = makeContent(trip: trip, now: now)
        XCTAssertEqual(state.phaseTitle, "Прибытие")
        XCTAssertEqual(state.legLabel, "Обратно · поезд №603", "После прибытия показывается обратное плечо")
        XCTAssertEqual(state.countdownTitle, "Вы прибыли")
        XCTAssertEqual(state.nextStopName, "Можно выходить в город")
        XCTAssertEqual(state.nextStopTime, TestTime.minsk("2026-12-29", 8, 0))
    }

    func testInCityPhaseCountsDownToStationAndShowsReturnLeg() {
        let now = TestTime.minsk("2026-12-29", 12, 0)
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .inCity)

        let state = makeContent(trip: trip, now: now)
        XCTAssertEqual(state.phaseRaw, "inCity")
        XCTAssertEqual(state.phaseTitle, "В городе")
        XCTAssertEqual(state.phaseSymbol, "building.2.fill")
        XCTAssertEqual(state.legLabel, "Обратно · поезд №603")
        XCTAssertEqual(state.countdownTitle, "До возвращения на вокзал")
        XCTAssertEqual(state.nextStopName, "Пора на вокзал")
        let stationTime = TestTime.minsk("2026-12-30", 17, 40)
        XCTAssertEqual(state.nextStopTime, stationTime)
        XCTAssertEqual(state.countdownDate, stationTime)
        // 29.12 12:00 − 29.12 06:45 = 5 ч 15 мин = 18 900 с; весь путь 39 ч 15 мин = 141 300 с.
        XCTAssertEqual(state.progress, 18_900.0 / 141_300.0, accuracy: 1e-9)
        XCTAssertEqual(state.returnDate, TestTime.minsk("2026-12-30", 18, 40))
    }

    func testReturnPreparationAndReturnTripForDirectRoute() {
        let returnDeparture = TestTime.minsk("2026-12-30", 18, 40)
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .returnPreparation)

        let before = makeContent(trip: trip, now: TestTime.minsk("2026-12-30", 17, 45))
        XCTAssertEqual(before.phaseTitle, "Пора возвращаться")
        XCTAssertEqual(before.countdownTitle, "До обратного поезда")
        XCTAssertEqual(before.legLabel, "Обратно · поезд №603")
        XCTAssertEqual(before.nextStopName, "Обратный поезд")
        XCTAssertEqual(before.nextStopTime, returnDeparture)

        let onBoard = makeContent(trip: trip, now: TestTime.minsk("2026-12-30", 19, 0))
        XCTAssertEqual(onBoard.nextStopName, "Прибытие домой")
        XCTAssertEqual(onBoard.nextStopTime, TestTime.minsk("2026-12-30", 22, 0))
        XCTAssertEqual(onBoard.legLabel, "Обратно · поезд №603")
    }

    // MARK: - Маршрут с пересадками

    func testTransferRouteOutboundLegLabels() {
        let now = TestTime.minsk("2026-12-28", 12, 0)
        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .preparation)

        XCTAssertEqual(
            makeContent(trip: trip, now: now).routeSummary,
            "№642 + №604 · 06:45–23:15",
            "В сводке перечислены все поезда туда и время возвращения"
        )

        let outbound = makeContent(trip: trip, phase: .outbound, now: now)
        XCTAssertEqual(outbound.legLabel, "Туда · поезд №642")
        XCTAssertEqual(outbound.countdownTitle, "До следующей станции")
        XCTAssertEqual(outbound.nextStopName, "Отправление из Светлогорск")
        XCTAssertEqual(outbound.nextStopTime, TestTime.minsk("2026-12-29", 6, 45))

        let transfer = makeContent(trip: trip, phase: .transfer, now: TestTime.minsk("2026-12-29", 7, 0))
        XCTAssertEqual(transfer.phaseTitle, "Пересадка туда")
        XCTAssertEqual(transfer.legLabel, "Туда · поезд №604")
        XCTAssertEqual(transfer.countdownTitle, "До следующего поезда")
        XCTAssertEqual(transfer.nextStopName, "Пересадка в Жлобин")
        XCTAssertEqual(transfer.nextStopTime, TestTime.minsk("2026-12-29", 7, 30))
    }

    func testTransferRouteOutboundBoardedUsesSecondLeg() {
        let now = TestTime.minsk("2026-12-29", 8, 15)
        var trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .outbound)
        trip.manual.boardedOutboundAt = now

        let state = makeContent(trip: trip, phase: .outbound, now: now)
        XCTAssertEqual(state.legLabel, "Туда · поезд №604")
        XCTAssertEqual(state.countdownTitle, "До следующей станции")
        XCTAssertEqual(state.nextStopName, "Прибытие в Гомель")
        XCTAssertEqual(state.nextStopTime, TestTime.minsk("2026-12-29", 11, 10))
    }

    func testTransferRouteArrivalAndCityUseFirstReturnLeg() {
        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .inCity)

        let arrival = makeContent(trip: trip, phase: .arrival, now: TestTime.minsk("2026-12-29", 11, 15))
        XCTAssertEqual(arrival.legLabel, "Обратно · поезд №603")
        XCTAssertEqual(arrival.countdownTitle, "Вы прибыли")
        XCTAssertEqual(arrival.nextStopName, "Можно выходить в город")
        XCTAssertEqual(arrival.nextStopTime, TestTime.minsk("2026-12-29", 11, 20))

        let city = makeContent(trip: trip, phase: .inCity, now: TestTime.minsk("2026-12-29", 13, 0))
        XCTAssertEqual(city.legLabel, "Обратно · поезд №603")
        XCTAssertEqual(city.countdownTitle, "До возвращения на вокзал")
        XCTAssertEqual(city.nextStopName, "Пора на вокзал")
        XCTAssertEqual(city.nextStopTime, TestTime.minsk("2026-12-30", 17, 40))
    }

    func testTransferRouteReturnPhases() {
        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .returnPreparation)

        let preparation = makeContent(trip: trip, now: TestTime.minsk("2026-12-30", 17, 50))
        XCTAssertEqual(preparation.countdownTitle, "До обратного поезда")
        XCTAssertEqual(preparation.legLabel, "Обратно · поезд №603")
        XCTAssertEqual(preparation.nextStopName, "Обратный поезд")
        XCTAssertEqual(preparation.nextStopTime, TestTime.minsk("2026-12-30", 18, 40))

        let onFirstReturnLeg = makeContent(trip: trip, phase: .returnTrip, now: TestTime.minsk("2026-12-30", 18, 50))
        XCTAssertEqual(onFirstReturnLeg.phaseTitle, "В пути домой")
        XCTAssertEqual(onFirstReturnLeg.legLabel, "Обратно · поезд №603")
        XCTAssertEqual(onFirstReturnLeg.countdownTitle, "До следующей станции")
        XCTAssertEqual(onFirstReturnLeg.nextStopName, "Пересадка в Жлобин")
        XCTAssertEqual(onFirstReturnLeg.nextStopTime, TestTime.minsk("2026-12-30", 21, 55))

        let returnTransfer = makeContent(trip: trip, phase: .returnTransfer, now: TestTime.minsk("2026-12-30", 21, 55))
        XCTAssertEqual(returnTransfer.phaseTitle, "Пересадка обратно")
        XCTAssertEqual(returnTransfer.legLabel, "Обратно · поезд №641")
        XCTAssertEqual(returnTransfer.countdownTitle, "До следующего поезда")
        XCTAssertEqual(returnTransfer.nextStopName, "Следующий поезд из Жлобин")
        XCTAssertEqual(returnTransfer.nextStopTime, TestTime.minsk("2026-12-30", 22, 25))
    }

    func testBoardedReturnUsesLastLegAndArrivalHomeEvent() {
        let now = TestTime.minsk("2026-12-30", 22, 30)
        var trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .returnTrip)
        trip.manual.boardedReturnAt = TestTime.minsk("2026-12-30", 22, 25)

        let state = makeContent(trip: trip, phase: .returnTrip, now: now)
        XCTAssertEqual(state.legLabel, "Обратно · поезд №641", "После посадки на второй обратный поезд показывается последнее плечо")
        XCTAssertEqual(state.countdownTitle, "До следующей станции")
        XCTAssertEqual(state.nextStopName, "Прибытие домой")
        XCTAssertEqual(state.nextStopTime, TestTime.minsk("2026-12-30", 23, 15))
    }

    // MARK: - Завершённая поездка

    func testCompletedTripContentForDirectAndTransferRoutes() {
        let now = TestTime.minsk("2026-12-31", 10, 0)

        let direct = makeContent(
            trip: makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .completed),
            now: now
        )
        XCTAssertEqual(direct.phaseRaw, "completed")
        XCTAssertEqual(direct.phaseTitle, "Поездка завершена")
        XCTAssertEqual(direct.phaseSymbol, "flag.checkered")
        XCTAssertEqual(direct.statusLine, TripPhase.completed.explanatoryText)
        XCTAssertEqual(direct.routeSummary, "№642 · 06:45–22:00")
        XCTAssertEqual(direct.legLabel, "Поездка завершена")
        XCTAssertEqual(direct.countdownTitle, "Поездка завершена")
        XCTAssertEqual(direct.nextStopName, "Поездка в архиве")
        XCTAssertNil(direct.nextStopTime)
        XCTAssertNil(direct.countdownDate)
        XCTAssertEqual(direct.progress, 1, accuracy: 1e-9)
        XCTAssertFalse(direct.isLiveData)
        XCTAssertEqual(direct.returnDate, TestTime.minsk("2026-12-30", 18, 40))

        let transfer = makeContent(
            trip: makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .completed),
            now: now
        )
        XCTAssertEqual(transfer.routeSummary, "№642 + №604 · 06:45–23:15")
        XCTAssertEqual(transfer.legLabel, "Поездка завершена")
        XCTAssertEqual(transfer.nextStopName, "Поездка в архиве")
        XCTAssertNil(transfer.countdownDate)
        XCTAssertEqual(transfer.progress, 1, accuracy: 1e-9)
        XCTAssertEqual(transfer.returnDate, TestTime.minsk("2026-12-30", 18, 40))
    }

    func testCompletedPhaseAlwaysReportsFullProgressEvenBeforeRouteEnd() {
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .completed)
        let state = makeContent(trip: trip, phase: .completed, now: TestTime.minsk("2026-12-28", 12, 0))
        XCTAssertEqual(state.progress, 1, accuracy: 1e-9, "Для completed прогресс фиксирован")
        XCTAssertNil(state.countdownDate)
        XCTAssertNil(state.nextStopTime)
        XCTAssertEqual(state.nextStopName, "Поездка в архиве")
    }

    // MARK: - Без маршрута

    func testContentWithoutRouteIsHonestAndEmpty() {
        let now = TestTime.minsk("2026-12-28", 12, 0)
        let trip = makeTrip(route: nil, ticketPurchased: false, phase: .planning)

        let state = makeContent(trip: trip, now: now)
        XCTAssertEqual(state.phaseRaw, "planning")
        XCTAssertEqual(state.phaseTitle, "Планирование")
        XCTAssertEqual(state.routeSummary, "Маршрут не выбран")
        XCTAssertEqual(state.legLabel, "Пунктир")
        XCTAssertEqual(state.countdownTitle, "До отправления")
        XCTAssertEqual(state.nextStopName, "Нет ближайших событий")
        XCTAssertNil(state.nextStopTime)
        XCTAssertNil(state.countdownDate)
        XCTAssertEqual(state.progress, 0, accuracy: 1e-9)
        XCTAssertFalse(state.isLiveData)
        XCTAssertNil(state.returnDate)
        XCTAssertEqual(state.updatedAt, now)
    }

    func testContentWithoutRouteInCompletedPhaseUsesCompletedLabels() {
        let now = TestTime.minsk("2026-12-31", 10, 0)
        let trip = makeTrip(route: nil, ticketPurchased: false, phase: .completed)

        let state = makeContent(trip: trip, now: now)
        XCTAssertEqual(state.phaseRaw, "completed")
        XCTAssertEqual(state.routeSummary, "Маршрут не выбран")
        XCTAssertEqual(state.legLabel, "Поездка завершена")
        XCTAssertEqual(state.countdownTitle, "Поездка завершена")
        XCTAssertEqual(state.nextStopName, "Поездка в архиве")
        XCTAssertNil(state.nextStopTime)
        XCTAssertNil(state.countdownDate)
        XCTAssertNil(state.returnDate)
        XCTAssertEqual(state.progress, 1, accuracy: 1e-9)
    }

    func testContentWithoutRouteInNonCompletedPhaseAlwaysUsesBrandLabel() {
        let now = TestTime.minsk("2026-12-28", 12, 0)
        for phase in TripPhase.allCases where phase != .completed {
            let trip = makeTrip(route: nil, ticketPurchased: true, phase: phase)
            let state = makeContent(trip: trip, now: now)
            XCTAssertEqual(state.legLabel, "Пунктир", phase.rawValue)
            XCTAssertEqual(state.routeSummary, "Маршрут не выбран", phase.rawValue)
            XCTAssertEqual(state.nextStopName, "Нет ближайших событий", phase.rawValue)
            XCTAssertNil(state.countdownDate, phase.rawValue)
            XCTAssertEqual(state.progress, 0, accuracy: 1e-9, phase.rawValue)
            XCTAssertFalse(state.isLiveData, phase.rawValue)
        }
    }

    // MARK: - Явная фаза и названия без справочника

    func testExplicitPhaseOverridesTripPhaseWithoutMutatingTrip() {
        let now = TestTime.minsk("2026-12-28", 12, 0)
        var trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation)

        let state = makeContent(trip: trip, phase: .outbound, now: now)
        XCTAssertEqual(state.phaseRaw, "outbound")
        XCTAssertEqual(state.phaseTitle, "В пути туда")
        XCTAssertEqual(state.countdownTitle, "До следующей станции")
        XCTAssertEqual(state.legLabel, "Туда · поезд №642")
        XCTAssertEqual(state.nextStopName, "Отправление из Светлогорск")
        XCTAssertEqual(trip.phase, .preparation, "Переданная фаза не меняет модель поездки")

        trip.phase = .outbound
        let derived = makeContent(trip: trip, now: now)
        XCTAssertEqual(derived.phaseRaw, "outbound", "Без явной фазы берётся trip.phase")
        XCTAssertEqual(derived.phaseTitle, "В пути туда")
    }

    func testMissingStationsUseIDsInEventTitles() {
        let now = TestTime.minsk("2026-12-28", 12, 0)
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation)
        let specific = TripActivityContentBuilder.content(
            for: trip,
            stations: [],
            now: now
        )
        XCTAssertEqual(specific.nextStopName, "Отправление из svetlogorsk")
        XCTAssertEqual(specific.routeSummary, "№642 · 06:45–22:00", "Сводка маршрута не зависит от справочника станций")

        let nearArrival = TripActivityContentBuilder.content(
            for: trip,
            stations: [],
            phase: .outbound,
            now: TestTime.minsk("2026-12-29", 7, 0)
        )
        XCTAssertEqual(nearArrival.nextStopName, "Прибытие в gomel")
    }

    // MARK: - Все фазы: заголовок обратного отсчёта и символ

    func testCountdownTitlesForEveryPhase() {
        let expected: [TripPhase: String] = [
            .planning: "До отправления",
            .routeSelected: "До отправления",
            .ticketsPurchased: "До отправления",
            .preparation: "До отправления",
            .outbound: "До следующей станции",
            .transfer: "До следующего поезда",
            .arrival: "Вы прибыли",
            .inCity: "До возвращения на вокзал",
            .returnPreparation: "До обратного поезда",
            .returnTrip: "До следующей станции",
            .returnTransfer: "До следующего поезда",
            .completed: "Поездка завершена"
        ]
        XCTAssertEqual(expected.count, TripPhase.allCases.count)

        let now = TestTime.minsk("2026-12-28", 12, 0)
        for phase in TripPhase.allCases {
            let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: phase)
            let state = makeContent(trip: trip, phase: phase, now: now)
            XCTAssertEqual(state.countdownTitle, expected[phase], phase.rawValue)
            XCTAssertEqual(state.phaseRaw, phase.rawValue, phase.rawValue)
            XCTAssertEqual(state.phaseTitle, phase.title, phase.rawValue)
            XCTAssertEqual(state.phaseSymbol, phase.icon, phase.rawValue)
            XCTAssertEqual(state.statusLine, phase.explanatoryText, phase.rawValue)
        }
    }

    func testContentMatchesJourneyEngineNextEvent() {
        let now = TestTime.minsk("2026-12-29", 13, 0)
        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .inCity)

        for phase in TripPhase.allCases {
            let state = makeContent(trip: trip, phase: phase, now: now)
            let event = JourneyEngine.nextEvent(for: trip, stations: stations, phase: phase, now: now)
            if phase == .completed {
                XCTAssertNil(event, "Для завершённой поездки событий нет")
                XCTAssertEqual(state.nextStopName, "Поездка в архиве")
                XCTAssertNil(state.nextStopTime)
                XCTAssertNil(state.countdownDate)
            } else {
                XCTAssertEqual(state.nextStopName, event?.title ?? "Нет ближайших событий", phase.rawValue)
                XCTAssertEqual(state.nextStopTime, event?.date, phase.rawValue)
                XCTAssertEqual(state.countdownDate, event?.date, phase.rawValue)
            }
        }
    }

    // MARK: - Минималистичные стили Live Activity

    func testPreparationStyleTransitionsFromGrayToSoonToStationWarning() {
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .preparation)
        let departure = TestTime.minsk("2026-12-29", 6, 45)

        let early = makeContent(trip: trip, now: TestTime.minsk("2026-12-28", 12, 0))
        XCTAssertEqual(early.style, .preparation)
        XCTAssertEqual(early.tone, .neutral)
        XCTAssertEqual(early.headline, "Подготовка")
        XCTAssertEqual(early.detailLine, "Поезд №642 · Светлогорск → Гомель")
        XCTAssertEqual(early.timerDate, departure)
        XCTAssertFalse(early.isStationWarning)
        XCTAssertTrue(early.lineStartName.isEmpty)
        XCTAssertTrue(early.lineEndName.isEmpty)

        let soon = makeContent(trip: trip, now: TestTime.minsk("2026-12-29", 6, 0))
        XCTAssertEqual(soon.style, .departureSoon)
        XCTAssertEqual(soon.tone, .accent)
        XCTAssertEqual(soon.headline, "До отправления поезда осталось")
        XCTAssertEqual(soon.timerDate, departure)
        XCTAssertFalse(soon.isStationWarning)

        let warning = makeContent(trip: trip, now: TestTime.minsk("2026-12-29", 6, 30))
        XCTAssertEqual(warning.style, .stationWarning)
        XCTAssertEqual(warning.tone, .warning)
        XCTAssertEqual(warning.headline, "Пора на вокзал")
        XCTAssertEqual(warning.detailLine, "Поезд №642 · Светлогорск → Гомель")
        XCTAssertEqual(warning.timerDate, departure)
        XCTAssertTrue(warning.isStationWarning)
    }

    func testTransitStyleShowsLineProgressAndArrivalTime() {
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .outbound)
        let state = makeContent(trip: trip, now: TestTime.minsk("2026-12-29", 7, 0))

        XCTAssertEqual(state.style, .transit)
        XCTAssertEqual(state.tone, .accent)
        XCTAssertEqual(state.headline, "В пути")
        XCTAssertEqual(state.detailLine, "Поезд №642")
        XCTAssertEqual(state.timerDate, TestTime.minsk("2026-12-29", 7, 50))
        XCTAssertEqual(state.lineStartName, "Светлогорск")
        XCTAssertEqual(state.lineEndName, "Гомель")
        XCTAssertEqual(state.lineStartDate, TestTime.minsk("2026-12-29", 6, 45))
        XCTAssertEqual(state.lineEndDate, TestTime.minsk("2026-12-29", 7, 50))
        XCTAssertEqual(state.lineProgress, 15.0 / 65.0, accuracy: 1e-9)
        XCTAssertFalse(state.isStationWarning)

        let returnTrip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .returnTrip)
        let homeward = makeContent(trip: returnTrip, now: TestTime.minsk("2026-12-30", 19, 0))
        XCTAssertEqual(homeward.style, .transit)
        XCTAssertEqual(homeward.tone, .accent)
        XCTAssertEqual(homeward.headline, "В пути домой")
        XCTAssertEqual(homeward.detailLine, "Поезд №603")
        XCTAssertEqual(homeward.timerDate, TestTime.minsk("2026-12-30", 22, 0))
        XCTAssertEqual(homeward.lineStartName, "Гомель")
        XCTAssertEqual(homeward.lineEndName, "Светлогорск")
        XCTAssertEqual(homeward.lineProgress, 20.0 / 200.0, accuracy: 1e-9)
        XCTAssertEqual(homeward.lineProgress, 0.1, accuracy: 1e-9)
    }

    func testTransitBeforeDepartureWithinTwentyMinutesShowsStationWarning() {
        let trip = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .outbound)
        let state = makeContent(trip: trip, now: TestTime.minsk("2026-12-29", 6, 30))

        XCTAssertEqual(state.style, .stationWarning)
        XCTAssertEqual(state.tone, .warning)
        XCTAssertEqual(state.headline, "Пора на вокзал")
        XCTAssertEqual(state.timerDate, TestTime.minsk("2026-12-29", 6, 45))
        XCTAssertTrue(state.isStationWarning)
        XCTAssertTrue(state.lineStartName.isEmpty)
    }

    func testTransferStyleUsesVioletAndEscalatesToWarningNearDeparture() {
        let trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .transfer)
        let nextDeparture = TestTime.minsk("2026-12-29", 8, 10)

        let calm = makeContent(trip: trip, now: TestTime.minsk("2026-12-29", 7, 0))
        XCTAssertEqual(calm.style, .transfer)
        XCTAssertEqual(calm.tone, .violet)
        XCTAssertEqual(calm.headline, "Пересадка")
        XCTAssertEqual(calm.detailLine, "Поезд №604 · Жлобин → Гомель")
        XCTAssertEqual(calm.timerDate, nextDeparture)
        XCTAssertFalse(calm.isStationWarning)

        let warning = makeContent(trip: trip, now: TestTime.minsk("2026-12-29", 8, 0))
        XCTAssertEqual(warning.style, .transfer)
        XCTAssertEqual(warning.tone, .warning)
        XCTAssertEqual(warning.headline, "Пересадка")
        XCTAssertEqual(warning.timerDate, nextDeparture)
        XCTAssertTrue(warning.isStationWarning)

        let returnTrip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .returnTransfer)
        let returnWarning = makeContent(trip: returnTrip, now: TestTime.minsk("2026-12-30", 22, 15))
        XCTAssertEqual(returnWarning.style, .transfer)
        XCTAssertEqual(returnWarning.tone, .warning)
        XCTAssertEqual(returnWarning.headline, "Пересадка")
        XCTAssertEqual(returnWarning.detailLine, "Поезд №641 · Жлобин → Светлогорск")
        XCTAssertEqual(returnWarning.timerDate, TestTime.minsk("2026-12-30", 22, 25))
        XCTAssertTrue(returnWarning.isStationWarning)
    }

    func testCityAndArrivalStylesAndReturnPreparationTransitions() {
        let direct = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .arrival)
        let arrival = makeContent(trip: direct, now: TestTime.minsk("2026-12-29", 7, 55))
        XCTAssertEqual(arrival.style, .city)
        XCTAssertEqual(arrival.tone, .positive)
        XCTAssertEqual(arrival.headline, "Прибытие")
        XCTAssertEqual(arrival.detailLine, "Обратный поезд №603 в 18:40 из Гомель")
        XCTAssertEqual(arrival.timerDate, TestTime.minsk("2026-12-29", 8, 0))

        let city = makeContent(
            trip: makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .inCity),
            now: TestTime.minsk("2026-12-29", 12, 0)
        )
        XCTAssertEqual(city.style, .city)
        XCTAssertEqual(city.tone, .positive)
        XCTAssertEqual(city.headline, "В городе")
        XCTAssertEqual(city.timerDate, TestTime.minsk("2026-12-30", 17, 40))
        XCTAssertFalse(city.isStationWarning)

        let lateCity = makeContent(
            trip: makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .inCity),
            now: TestTime.minsk("2026-12-30", 18, 25)
        )
        XCTAssertEqual(lateCity.style, .stationWarning)
        XCTAssertEqual(lateCity.tone, .warning)
        XCTAssertEqual(lateCity.headline, "Пора на вокзал")
        XCTAssertEqual(lateCity.detailLine, "Обратный поезд №603 в 18:40")
        XCTAssertEqual(lateCity.timerDate, TestTime.minsk("2026-12-30", 18, 40))
        XCTAssertTrue(lateCity.isStationWarning)

        let returnPrep = makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .returnPreparation)
        let early = makeContent(trip: returnPrep, now: TestTime.minsk("2026-12-30", 17, 0))
        XCTAssertEqual(early.style, .preparation)
        XCTAssertEqual(early.tone, .neutral)
        XCTAssertEqual(early.headline, "Подготовка")
        XCTAssertEqual(early.detailLine, "Обратный поезд №603 · Гомель → Светлогорск")
        XCTAssertEqual(early.timerDate, TestTime.minsk("2026-12-30", 18, 40))

        let soon = makeContent(trip: returnPrep, now: TestTime.minsk("2026-12-30", 17, 45))
        XCTAssertEqual(soon.style, .departureSoon)
        XCTAssertEqual(soon.tone, .accent)
        XCTAssertEqual(soon.headline, "До отправления поезда осталось")

        let warning = makeContent(trip: returnPrep, now: TestTime.minsk("2026-12-30", 18, 25))
        XCTAssertEqual(warning.style, .stationWarning)
        XCTAssertEqual(warning.tone, .warning)
        XCTAssertEqual(warning.headline, "Пора на вокзал")
        XCTAssertTrue(warning.isStationWarning)
    }

    func testCompletedAndIdleStylesStayNeutralWithoutTimer() {
        let completed = makeContent(
            trip: makeTrip(route: makeDirectRoute(), ticketPurchased: true, phase: .completed),
            now: TestTime.minsk("2026-12-31", 10, 0)
        )
        XCTAssertEqual(completed.style, .completed)
        XCTAssertEqual(completed.tone, .neutral)
        XCTAssertEqual(completed.headline, "Поездка завершена")
        XCTAssertEqual(completed.detailLine, "Поездка в архиве")
        XCTAssertNil(completed.timerDate)
        XCTAssertFalse(completed.isStationWarning)

        let idle = makeContent(
            trip: makeTrip(route: nil, ticketPurchased: false, phase: .planning),
            now: TestTime.minsk("2026-12-28", 12, 0)
        )
        XCTAssertEqual(idle.style, .idle)
        XCTAssertEqual(idle.tone, .neutral)
        XCTAssertEqual(idle.headline, "Пунктир")
        XCTAssertEqual(idle.detailLine, "Маршрут не выбран")
        XCTAssertNil(idle.timerDate)
        XCTAssertEqual(idle.lineProgress, 0, accuracy: 1e-9)
        XCTAssertFalse(idle.isStationWarning)
    }
}

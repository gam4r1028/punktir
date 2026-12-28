import XCTest
import CoreLocation
@testable import Punktir

final class LocationMatchingServiceTests: XCTestCase {
    private let stations = makeCoreStations()

    private func location(_ latitude: Double, _ longitude: Double) -> CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }

    private func station(_ id: String) throws -> Station {
        try XCTUnwrap(stations.first { $0.id == id })
    }

    private func makeTransferTrip(boardedOutbound: Bool = false, boardedReturn: Bool = false) -> Trip {
        var trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .ticketsPurchased)
        if boardedOutbound {
            trip.manual.boardedOutboundAt = TestTime.minsk("2026-12-29", 8, 15)
        }
        if boardedReturn {
            trip.manual.boardedReturnAt = TestTime.minsk("2026-12-30", 22, 30)
        }
        return trip
    }

    // MARK: - Константы

    func testNearStationConstants() {
        XCTAssertEqual(LocationMatchingService.nearStationRadius, 2_000)
        XCTAssertEqual(LocationMatchingService.offRouteThreshold, 5_000)
    }

    // MARK: - Нет данных для сопоставления

    func testMatchIsNilWithoutRouteOrStations() {
        let gomel = location(52.4306959, 30.9907826)
        XCTAssertNil(
            LocationMatchingService.match(
                location: gomel,
                trip: makeTrip(phase: .preparation),
                stations: stations,
                phase: .preparation
            ),
            "Без выбранного маршрута сопоставление невозможно"
        )

        let trip = makeTransferTrip()
        XCTAssertNil(LocationMatchingService.match(location: gomel, trip: trip, stations: [], phase: .outbound))

        let invalidStations = [
            makeStation(id: "zero", shortName: "Ноль", latitude: 0, longitude: 0),
            makeStation(id: "badlat", shortName: "Широта", latitude: 95, longitude: 30),
            makeStation(id: "badlon", shortName: "Долгота", latitude: 52, longitude: 200)
        ]
        XCTAssertNil(LocationMatchingService.match(location: gomel, trip: trip, stations: invalidStations, phase: .outbound))
        XCTAssertNil(LocationMatchingService.nearestStation(to: gomel, stations: invalidStations))
    }

    func testCompletedPhaseReturnsNearestStationOnly() throws {
        let trip = makeTransferTrip()
        let gomel = try station("gomel")
        let result = try XCTUnwrap(
            LocationMatchingService.match(
                location: location(gomel.latitude + 0.0009, gomel.longitude),
                trip: trip,
                stations: stations,
                phase: .completed
            )
        )

        XCTAssertEqual(result.nearestStationID, "gomel")
        XCTAssertEqual(result.nearestStationName, "Гомель")
        XCTAssertEqual(result.nearestDistance, 100, accuracy: 5)
        XCTAssertNil(result.legIndex)
        XCTAssertNil(result.legOriginStationID)
        XCTAssertNil(result.legDestinationStationID)
        XCTAssertNil(result.nextStationID)
        XCTAssertNil(result.nextStationName)
        XCTAssertNil(result.distanceToNextStation)
        XCTAssertNil(result.distanceFromLegLine)
        XCTAssertNil(result.legProgress)
        XCTAssertFalse(result.isNearNextStation)
    }

    func testMissingLegStationsFallBackToNearestStationOnly() throws {
        // В справочнике нет Жлобина — конечную станцию первого плеча сопоставить нельзя.
        let withoutZhlobin = stations.filter { $0.id != "zhlobin" }
        let zhlobin = try station("zhlobin")
        let outbound = try XCTUnwrap(
            LocationMatchingService.match(
                location: location(zhlobin.latitude, zhlobin.longitude),
                trip: makeTransferTrip(),
                stations: withoutZhlobin,
                phase: .outbound
            )
        )
        XCTAssertEqual(outbound.nearestStationID, "svetlogorsk", "Ближайшая из оставшихся станций — Светлогорск")
        XCTAssertNil(outbound.legIndex)
        XCTAssertNil(outbound.legOriginStationID)
        XCTAssertNil(outbound.legDestinationStationID)
        XCTAssertNil(outbound.nextStationID)
        XCTAssertNil(outbound.distanceToNextStation)
        XCTAssertNil(outbound.distanceFromLegLine)
        XCTAssertNil(outbound.legProgress)
        XCTAssertFalse(outbound.isNearNextStation)

        // В справочнике нет Гомеля — отсутствует станция отправления обратного плеча (индекс 2).
        let withoutGomel = stations.filter { $0.id != "gomel" }
        let inbound = try XCTUnwrap(
            LocationMatchingService.match(
                location: location(zhlobin.latitude, zhlobin.longitude),
                trip: makeTransferTrip(),
                stations: withoutGomel,
                phase: .inCity
            )
        )
        XCTAssertEqual(inbound.nearestStationID, "zhlobin")
        XCTAssertNil(inbound.legIndex)
        XCTAssertNil(inbound.nextStationID)
        XCTAssertNil(inbound.legProgress)

        // Координаты станции на плече недостоверны — плечо не строится.
        let brokenCoordinates = stations.map { station -> Station in
            guard station.id == "zhlobin" else { return station }
            return makeStation(
                id: station.id,
                shortName: station.shortName,
                expressCode: station.expressCode,
                latitude: 0,
                longitude: 0
            )
        }
        let svetlogorsk = try station("svetlogorsk")
        let broken = try XCTUnwrap(
            LocationMatchingService.match(
                location: location(svetlogorsk.latitude, svetlogorsk.longitude),
                trip: makeTransferTrip(),
                stations: brokenCoordinates,
                phase: .outbound
            )
        )
        XCTAssertEqual(broken.nearestStationID, "svetlogorsk")
        XCTAssertNil(broken.legIndex)
        XCTAssertNil(broken.distanceToNextStation)
    }

    // MARK: - Плечи маршрута с пересадкой

    func testPreparationPhaseUsesFirstOutboundLeg() throws {
        let svetlogorsk = try station("svetlogorsk")
        let result = try XCTUnwrap(
            LocationMatchingService.match(
                location: location(svetlogorsk.latitude, svetlogorsk.longitude),
                trip: makeTransferTrip(),
                stations: stations,
                phase: .preparation
            )
        )

        XCTAssertEqual(result.nearestStationID, "svetlogorsk")
        XCTAssertEqual(result.nearestStationName, "Светлогорск")
        XCTAssertEqual(result.nearestDistance, 0, accuracy: 1)
        XCTAssertEqual(result.legIndex, 0)
        XCTAssertEqual(result.legOriginStationID, "svetlogorsk")
        XCTAssertEqual(result.legDestinationStationID, "zhlobin")
        XCTAssertEqual(result.nextStationID, "zhlobin")
        XCTAssertEqual(result.nextStationName, "Жлобин")
        XCTAssertEqual(try XCTUnwrap(result.distanceToNextStation), 36_051, accuracy: 600)
        XCTAssertEqual(try XCTUnwrap(result.distanceFromLegLine), 0, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(result.legProgress), 0, accuracy: 1e-6)
        XCTAssertFalse(result.isNearNextStation)
    }

    func testOutboundLegAtZhlobinIsCompleteAndNearNextStation() throws {
        let zhlobin = try station("zhlobin")
        let result = try XCTUnwrap(
            LocationMatchingService.match(
                location: location(zhlobin.latitude, zhlobin.longitude),
                trip: makeTransferTrip(),
                stations: stations,
                phase: .outbound
            )
        )

        XCTAssertEqual(result.nearestStationID, "zhlobin")
        XCTAssertEqual(result.nearestStationName, "Жлобин")
        XCTAssertEqual(result.nearestDistance, 0, accuracy: 1)
        XCTAssertEqual(result.legIndex, 0)
        XCTAssertEqual(result.legOriginStationID, "svetlogorsk")
        XCTAssertEqual(result.legDestinationStationID, "zhlobin")
        XCTAssertEqual(result.nextStationID, "zhlobin")
        XCTAssertEqual(result.nextStationName, "Жлобин")
        XCTAssertEqual(try XCTUnwrap(result.distanceToNextStation), 0, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(result.distanceFromLegLine), 0, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(result.legProgress), 1, accuracy: 1e-6)
        XCTAssertTrue(result.isNearNextStation)
    }

    func testOutboundLegProgressAlongSegment() throws {
        let svetlogorsk = try station("svetlogorsk")
        let zhlobin = try station("zhlobin")
        // Точка на 40% пути в той же равнопромежуточной проекции, что использует сервис.
        let probe = location(
            svetlogorsk.latitude + 0.4 * (zhlobin.latitude - svetlogorsk.latitude),
            svetlogorsk.longitude + 0.4 * (zhlobin.longitude - svetlogorsk.longitude)
        )
        let result = try XCTUnwrap(
            LocationMatchingService.match(
                location: probe,
                trip: makeTransferTrip(),
                stations: stations,
                phase: .outbound
            )
        )

        XCTAssertEqual(result.nearestStationID, "svetlogorsk")
        XCTAssertEqual(try XCTUnwrap(result.nearestDistance), 14_430, accuracy: 80)
        XCTAssertEqual(result.legIndex, 0)
        XCTAssertEqual(result.legOriginStationID, "svetlogorsk")
        XCTAssertEqual(result.legDestinationStationID, "zhlobin")
        XCTAssertEqual(result.nextStationID, "zhlobin")
        XCTAssertEqual(result.nextStationName, "Жлобин")
        XCTAssertEqual(try XCTUnwrap(result.legProgress), 0.4, accuracy: 0.002)
        XCTAssertEqual(try XCTUnwrap(result.distanceToNextStation), 21_621, accuracy: 150)
        XCTAssertEqual(try XCTUnwrap(result.distanceFromLegLine), 0, accuracy: 1)
        XCTAssertFalse(result.isNearNextStation)
    }

    func testNearStationBoundaryAroundTwoKilometres() throws {
        let zhlobin = try station("zhlobin")
        let trip = makeTransferTrip()

        // 0,017° широты к северу от Жлобина ≈ 1 890 м — в пределах радиуса 2 км.
        let nearProbe = location(zhlobin.latitude + 0.017, zhlobin.longitude)
        let near = try XCTUnwrap(
            LocationMatchingService.match(location: nearProbe, trip: trip, stations: stations, phase: .outbound)
        )
        XCTAssertEqual(near.nearestStationID, "zhlobin")
        XCTAssertEqual(try XCTUnwrap(near.nearestDistance), 1_890, accuracy: 60)
        XCTAssertEqual(try XCTUnwrap(near.distanceToNextStation), 1_890, accuracy: 60)
        XCTAssertEqual(try XCTUnwrap(near.distanceFromLegLine), 1_890, accuracy: 60)
        XCTAssertEqual(try XCTUnwrap(near.legProgress), 1, accuracy: 1e-6, "Точка за конечной станцией ограничивается концом отрезка")
        XCTAssertTrue(near.isNearNextStation)

        // 0,019° широты ≈ 2 113 м — уже за пределами радиуса.
        let farProbe = location(zhlobin.latitude + 0.019, zhlobin.longitude)
        let far = try XCTUnwrap(
            LocationMatchingService.match(location: farProbe, trip: trip, stations: stations, phase: .outbound)
        )
        XCTAssertEqual(far.nearestStationID, "zhlobin")
        XCTAssertEqual(try XCTUnwrap(far.nearestDistance), 2_113, accuracy: 60)
        XCTAssertEqual(try XCTUnwrap(far.distanceToNextStation), 2_113, accuracy: 60)
        XCTAssertEqual(try XCTUnwrap(far.distanceFromLegLine), 2_113, accuracy: 60)
        XCTAssertEqual(try XCTUnwrap(far.legProgress), 1, accuracy: 1e-6)
        XCTAssertFalse(far.isNearNextStation)
    }

    func testTransferPhaseUsesSecondOutboundLeg() throws {
        let zhlobin = try station("zhlobin")
        let result = try XCTUnwrap(
            LocationMatchingService.match(
                location: location(zhlobin.latitude, zhlobin.longitude),
                trip: makeTransferTrip(),
                stations: stations,
                phase: .transfer
            )
        )

        XCTAssertEqual(result.nearestStationID, "zhlobin")
        XCTAssertEqual(result.nearestStationName, "Жлобин")
        XCTAssertEqual(result.nearestDistance, 0, accuracy: 1)
        XCTAssertEqual(result.legIndex, 1)
        XCTAssertEqual(result.legOriginStationID, "zhlobin")
        XCTAssertEqual(result.legDestinationStationID, "gomel")
        XCTAssertEqual(result.nextStationID, "gomel")
        XCTAssertEqual(result.nextStationName, "Гомель")
        XCTAssertEqual(try XCTUnwrap(result.distanceToNextStation), 82_161, accuracy: 1_000)
        XCTAssertEqual(try XCTUnwrap(result.distanceFromLegLine), 0, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(result.legProgress), 0, accuracy: 1e-6)
        XCTAssertFalse(result.isNearNextStation)
    }

    func testBoardedOutboundUsesSecondLegAndDetectsApproachToGomel() throws {
        let gomel = try station("gomel")
        // Точка в 0,002° широты (~222 м) к северу от Гомеля.
        let probe = location(gomel.latitude + 0.002, gomel.longitude)
        let result = try XCTUnwrap(
            LocationMatchingService.match(
                location: probe,
                trip: makeTransferTrip(boardedOutbound: true),
                stations: stations,
                phase: .outbound
            )
        )

        XCTAssertEqual(result.nearestStationID, "gomel")
        XCTAssertEqual(result.nearestStationName, "Гомель")
        XCTAssertEqual(try XCTUnwrap(result.nearestDistance), 222, accuracy: 15)
        XCTAssertEqual(result.legIndex, 1)
        XCTAssertEqual(result.legOriginStationID, "zhlobin")
        XCTAssertEqual(result.legDestinationStationID, "gomel")
        XCTAssertEqual(result.nextStationID, "gomel")
        XCTAssertEqual(result.nextStationName, "Гомель")
        XCTAssertEqual(try XCTUnwrap(result.distanceToNextStation), 222, accuracy: 15)
        XCTAssertEqual(try XCTUnwrap(result.distanceFromLegLine), 175, accuracy: 15, "Смещение перпендикулярно диагональному плечу")
        XCTAssertEqual(try XCTUnwrap(result.legProgress), 0.998, accuracy: 0.002)
        XCTAssertTrue(result.isNearNextStation)
    }

    func testMidRoutePointBetweenZhlobinAndGomel() throws {
        let zhlobin = try station("zhlobin")
        let gomel = try station("gomel")
        // Точка на 60% пути Жлобин → Гомель: ближе к Гомелю (33 км против 49 км от Жлобина).
        let probe = location(
            zhlobin.latitude + 0.6 * (gomel.latitude - zhlobin.latitude),
            zhlobin.longitude + 0.6 * (gomel.longitude - zhlobin.longitude)
        )
        let result = try XCTUnwrap(
            LocationMatchingService.match(
                location: probe,
                trip: makeTransferTrip(boardedOutbound: true),
                stations: stations,
                phase: .outbound
            )
        )

        XCTAssertEqual(result.legIndex, 1)
        XCTAssertEqual(result.legOriginStationID, "zhlobin")
        XCTAssertEqual(result.legDestinationStationID, "gomel")
        XCTAssertEqual(result.nextStationID, "gomel")
        XCTAssertEqual(result.nextStationName, "Гомель")
        XCTAssertEqual(try XCTUnwrap(result.legProgress), 0.6, accuracy: 0.002)
        XCTAssertEqual(try XCTUnwrap(result.distanceToNextStation), 32_864, accuracy: 300)
        XCTAssertEqual(try XCTUnwrap(result.distanceFromLegLine), 0, accuracy: 1)
        XCTAssertFalse(result.isNearNextStation)
    }

    // MARK: - Обратная дорога

    func testArrivalCityAndReturnPhasesUseFirstReturnLeg() throws {
        let gomel = try station("gomel")
        let probe = location(gomel.latitude, gomel.longitude)
        let trip = makeTransferTrip()

        for phase in [TripPhase.arrival, .inCity, .returnPreparation, .returnTrip] {
            let result = try XCTUnwrap(
                LocationMatchingService.match(location: probe, trip: trip, stations: stations, phase: phase),
                "Фаза \(phase.rawValue)"
            )
            let label = "Фаза \(phase.rawValue)"
            XCTAssertEqual(result.nearestStationID, "gomel", label)
            XCTAssertEqual(result.nearestStationName, "Гомель", label)
            XCTAssertEqual(result.nearestDistance, 0, accuracy: 1, label)
            XCTAssertEqual(result.legIndex, 2, label)
            XCTAssertEqual(result.legOriginStationID, "gomel", label)
            XCTAssertEqual(result.legDestinationStationID, "zhlobin", label)
            XCTAssertEqual(result.nextStationID, "zhlobin", label)
            XCTAssertEqual(result.nextStationName, "Жлобин", label)
            XCTAssertEqual(try XCTUnwrap(result.distanceToNextStation), 82_161, accuracy: 1_000, label)
            XCTAssertEqual(try XCTUnwrap(result.distanceFromLegLine), 0, accuracy: 1, label)
            XCTAssertEqual(try XCTUnwrap(result.legProgress), 0, accuracy: 1e-6, label)
            XCTAssertFalse(result.isNearNextStation, label)
        }
    }

    func testReturnTransferAndBoardedReturnUseLastLeg() throws {
        let zhlobin = try station("zhlobin")
        let probe = location(zhlobin.latitude, zhlobin.longitude)

        let returnTrip = try XCTUnwrap(
            LocationMatchingService.match(
                location: probe,
                trip: makeTransferTrip(boardedReturn: true),
                stations: stations,
                phase: .returnTrip
            )
        )
        let returnTransfer = try XCTUnwrap(
            LocationMatchingService.match(
                location: probe,
                trip: makeTransferTrip(),
                stations: stations,
                phase: .returnTransfer
            )
        )

        for result in [returnTrip, returnTransfer] {
            XCTAssertEqual(result.nearestStationID, "zhlobin")
            XCTAssertEqual(result.nearestStationName, "Жлобин")
            XCTAssertEqual(result.nearestDistance, 0, accuracy: 1)
            XCTAssertEqual(result.legIndex, 3)
            XCTAssertEqual(result.legOriginStationID, "zhlobin")
            XCTAssertEqual(result.legDestinationStationID, "svetlogorsk")
            XCTAssertEqual(result.nextStationID, "svetlogorsk")
            XCTAssertEqual(result.nextStationName, "Светлогорск")
            XCTAssertEqual(try XCTUnwrap(result.distanceToNextStation), 36_051, accuracy: 600)
            XCTAssertEqual(try XCTUnwrap(result.distanceFromLegLine), 0, accuracy: 1)
            XCTAssertEqual(try XCTUnwrap(result.legProgress), 0, accuracy: 1e-6)
            XCTAssertFalse(result.isNearNextStation)
        }
    }

    // MARK: - Ближайшая станция

    func testNearestStationSkipsInvalidCoordinates() throws {
        var catalog: [Station] = [
            makeStation(id: "zero", shortName: "Ноль", latitude: 0, longitude: 0),
            makeStation(id: "badlat", shortName: "Широта", latitude: 95, longitude: 30),
            makeStation(id: "badlon", shortName: "Долгота", latitude: 52, longitude: 200),
            makeStation(id: "negative", shortName: "Отрицательная", latitude: 52.43, longitude: -181)
        ]
        catalog.append(contentsOf: stations)

        let gomel = try station("gomel")
        let nearGomel = location(gomel.latitude + 0.0009, gomel.longitude)
        let nearestGomel = try XCTUnwrap(LocationMatchingService.nearestStation(to: nearGomel, stations: catalog))
        XCTAssertEqual(nearestGomel.station.id, "gomel")
        XCTAssertEqual(nearestGomel.station.shortName, "Гомель")
        XCTAssertEqual(nearestGomel.distance, 100, accuracy: 5)

        let svetlogorsk = try station("svetlogorsk")
        let atSvetlogorsk = try XCTUnwrap(
            LocationMatchingService.nearestStation(
                to: location(svetlogorsk.latitude, svetlogorsk.longitude),
                stations: catalog
            )
        )
        XCTAssertEqual(atSvetlogorsk.station.id, "svetlogorsk")
        XCTAssertEqual(atSvetlogorsk.distance, 0, accuracy: 1)

        let zhlobin = try station("zhlobin")
        let atZhlobin = try XCTUnwrap(
            LocationMatchingService.nearestStation(
                to: location(zhlobin.latitude, zhlobin.longitude),
                stations: catalog
            )
        )
        XCTAssertEqual(atZhlobin.station.id, "zhlobin")
        XCTAssertEqual(atZhlobin.distance, 0, accuracy: 1)

        let kalinkovichi = try station("kalinkovichi")
        let atKalinkovichi = try XCTUnwrap(
            LocationMatchingService.nearestStation(
                to: location(kalinkovichi.latitude + 0.0005, kalinkovichi.longitude),
                stations: catalog
            )
        )
        XCTAssertEqual(atKalinkovichi.station.id, "kalinkovichi")
        XCTAssertEqual(atKalinkovichi.distance, 56, accuracy: 5)
    }
}

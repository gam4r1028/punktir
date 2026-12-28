import XCTest
import Foundation
@testable import Punktir

final class BundledResourcesTests: XCTestCase {
    // MARK: - Станции

    func testLoadStationsFromAppBundle() throws {
        let stations = BundledResources.loadStations()
        XCTAssertEqual(stations.map(\.id), ["svetlogorsk", "zhlobin", "kalinkovichi", "gomel"])
        XCTAssertEqual(stations, BundledResources.verifiedStations, "Ресурс должен совпадать с проверенным резервным набором")
        XCTAssertTrue(stations.allSatisfy(\.hasValidCoordinate))
        XCTAssertTrue(stations.allSatisfy { !$0.isCustom })

        let byID = Dictionary(uniqueKeysWithValues: stations.map { ($0.id, $0) })

        let svetlogorsk = try XCTUnwrap(byID["svetlogorsk"])
        XCTAssertEqual(svetlogorsk.name, "Светлогорск-на-Березине")
        XCTAssertEqual(svetlogorsk.shortName, "Светлогорск")
        XCTAssertEqual(svetlogorsk.city, "Светлогорск")
        XCTAssertEqual(svetlogorsk.expressCode, "2100217")
        XCTAssertNil(svetlogorsk.esrCode)
        XCTAssertEqual(svetlogorsk.latitude, 52.630939, accuracy: 1e-9)
        XCTAssertEqual(svetlogorsk.longitude, 29.7149888, accuracy: 1e-9)

        let zhlobin = try XCTUnwrap(byID["zhlobin"])
        XCTAssertEqual(zhlobin.shortName, "Жлобин")
        XCTAssertEqual(zhlobin.expressCode, "2100080")
        XCTAssertEqual(zhlobin.latitude, 52.8901755, accuracy: 1e-9)
        XCTAssertEqual(zhlobin.longitude, 30.0367368, accuracy: 1e-9)

        let kalinkovichi = try XCTUnwrap(byID["kalinkovichi"])
        XCTAssertEqual(kalinkovichi.shortName, "Калинковичи")
        XCTAssertEqual(kalinkovichi.expressCode, "2100090")
        XCTAssertEqual(kalinkovichi.latitude, 52.1389775, accuracy: 1e-9)
        XCTAssertEqual(kalinkovichi.longitude, 29.3134736, accuracy: 1e-9)

        let gomel = try XCTUnwrap(byID["gomel"])
        XCTAssertEqual(gomel.shortName, "Гомель")
        XCTAssertEqual(gomel.expressCode, "2100100")
        XCTAssertEqual(gomel.latitude, 52.4306959, accuracy: 1e-9)
        XCTAssertEqual(gomel.longitude, 30.9907826, accuracy: 1e-9)
    }

    func testMissingResourcesFallBackToVerifiedStationsAndEmptySnapshot() {
        // В тестовом бандле нет копии ресурсов приложения — проверяем резервный путь.
        let emptyBundle = Bundle(for: type(of: self))
        XCTAssertNil(emptyBundle.url(forResource: "stations", withExtension: "json"))
        XCTAssertNil(emptyBundle.url(forResource: "routes", withExtension: "json"))

        let stations = BundledResources.loadStations(bundle: emptyBundle)
        XCTAssertEqual(stations, BundledResources.verifiedStations)
        XCTAssertEqual(stations.count, 4)

        let snapshot = BundledResources.loadSnapshot(bundle: emptyBundle)
        XCTAssertEqual(snapshot.schemaVersion, 1)
        XCTAssertEqual(snapshot.status, .unavailable)
        XCTAssertEqual(snapshot.method, .bundled)
        XCTAssertEqual(snapshot.fetchedAt, Date(timeIntervalSince1970: 0))
        XCTAssertEqual(
            snapshot.note,
            "Встроенный снимок расписания не найден. Обновите расписание или импортируйте снимок."
        )
        XCTAssertTrue(snapshot.segments.isEmpty)
        XCTAssertEqual(snapshot.source, "Белорусская железная дорога")
        XCTAssertEqual(snapshot.sourceURL, "https://pass.rw.by/")
    }

    // MARK: - Встроенный снимок расписания

    func testBundledSnapshotIsHonestManualSnapshot() throws {
        let snapshot = BundledResources.loadSnapshot()

        XCTAssertEqual(snapshot.schemaVersion, 1)
        XCTAssertEqual(snapshot.status, .manual, "Встроенный снимок никогда не выдаётся за live")
        XCTAssertEqual(snapshot.method, .bundled)
        XCTAssertEqual(snapshot.source, "Белорусская железная дорога")
        XCTAssertEqual(snapshot.sourceURL, "https://pass.rw.by/")
        XCTAssertTrue(snapshot.note.contains("не live-данные"))

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let fetchedAt = try XCTUnwrap(formatter.date(from: "2026-12-27T15:23:15Z"))
        XCTAssertEqual(snapshot.fetchedAt, fetchedAt)

        XCTAssertEqual(snapshot.segments.count, 186)
        XCTAssertEqual(Set(snapshot.segments.map(\.id)).count, 186, "Идентификаторы сегментов уникальны")
        XCTAssertTrue(snapshot.segments.allSatisfy { $0.dataStatus == .manual }, "Все сегменты помечены как ручной снимок")
        XCTAssertTrue(snapshot.segments.allSatisfy { $0.dataMethod == .bundled })
        XCTAssertTrue(snapshot.segments.allSatisfy { $0.fetchedAt != nil })
        XCTAssertTrue(snapshot.segments.allSatisfy { $0.sourceURL?.hasPrefix("https://pass.rw.by/") == true })
        XCTAssertTrue(snapshot.segments.allSatisfy { !$0.trainNumber.isEmpty && !$0.title.isEmpty })

        // Снимок покрывает только два дня сценария.
        XCTAssertEqual(snapshot.coveredDays, ["2026-12-29", "2026-12-30"])
        let stationIDs = Set(BundledResources.loadStations().map(\.id))
        for segment in snapshot.segments {
            XCTAssertTrue(snapshot.coveredDays.contains(segment.dayKey), segment.id)
            XCTAssertTrue(stationIDs.contains(segment.fromStationID), segment.id)
            XCTAssertTrue(stationIDs.contains(segment.toStationID), segment.id)
            XCTAssertNotEqual(segment.fromStationID, segment.toStationID, segment.id)
            XCTAssertLessThan(segment.departure, segment.arrival, segment.id)
            XCTAssertEqual(
                segment.arrival.timeIntervalSince(segment.departure),
                TimeInterval(segment.durationMinutes * 60),
                accuracy: 0.5,
                "Длительность сегмента согласована со временем прибытия: \(segment.id)"
            )
        }

        // Четыре сегмента без продажи и без цен честно помечены только как недоступные для покупки.
        let notForSale = snapshot.segments.filter { !$0.ticketSalesAllowed }
        XCTAssertEqual(notForSale.count, 4)
        XCTAssertTrue(notForSale.allSatisfy { $0.fares.isEmpty && $0.minPrice == nil && !$0.isAvailableForSale })
        let forSale = snapshot.segments.filter(\.ticketSalesAllowed)
        XCTAssertEqual(forSale.count, 182)
        XCTAssertTrue(forSale.allSatisfy { $0.minPrice != nil })
        XCTAssertTrue(forSale.allSatisfy(\.isAvailableForSale))
        XCTAssertTrue(snapshot.segments.allSatisfy { segment in
            segment.ticketSalesAllowed || segment.fares.isEmpty
        })
    }

    // MARK: - Тип поезда в JSON

    func testTrainTypeDecodesSiteCodesAndCamelCaseAndEncodesRawValue() throws {
        let decoder = JSONDecoder()
        let decoderCodes: [(String, TrainType)] = [
            ("\"regional_economy\"", .regionalEconomy),
            ("\"regional_business\"", .regionalBusiness),
            ("\"interregional_economy\"", .interregionalEconomy),
            ("\"interregional_business\"", .interregionalBusiness),
            ("\"international\"", .international),
            ("\"mezhdunarodnye\"", .international),
            ("\"unknown_code\"", .other),
            ("\"interregionalEconomy\"", .interregionalEconomy),
            ("\"regionalEconomy\"", .regionalEconomy),
            ("\"regionalBusiness\"", .regionalBusiness),
            ("\"interregionalBusiness\"", .interregionalBusiness),
            ("\"other\"", .other)
        ]
        for (json, expected) in decoderCodes {
            let decoded = try decoder.decode(TrainType.self, from: Data(json.utf8))
            XCTAssertEqual(decoded, expected, json)
        }

        let encoder = JSONEncoder()
        for type in TrainType.allCases {
            let encoded = String(decoding: try encoder.encode(type), as: UTF8.self)
            XCTAssertEqual(encoded, "\"\(type.rawValue)\"", "Состояние и резервные копии пишут rawValue")
            let roundTrip = try decoder.decode(TrainType.self, from: Data(encoded.utf8))
            XCTAssertEqual(roundTrip, type)
        }

        // Сегмент в формате routes.json (код сайта) декодируется без потери типа.
        let segmentJSON = """
        {
          "id": "seg-1",
          "trainNumber": "622Б",
          "title": "Тест",
          "fromStationID": "svetlogorsk",
          "toStationID": "gomel",
          "trainType": "interregional_economy",
          "departure": "2026-12-29T01:17:00Z",
          "arrival": "2026-12-29T04:29:00Z",
          "durationMinutes": 192,
          "fares": [],
          "ticketSalesAllowed": true,
          "daysDescription": "ежедневно",
          "dataStatus": "manual",
          "dataMethod": "bundled",
          "fetchedAt": "2026-12-27T15:23:15Z",
          "sourceURL": "https://pass.rw.by/"
        }
        """
        let segment = try PunktirJSON.decode(TrainSegment.self, from: Data(segmentJSON.utf8))
        XCTAssertEqual(segment.trainType, .interregionalEconomy)
        XCTAssertEqual(segment.id, "seg-1")
        XCTAssertEqual(segment.dataStatus, .manual)
        XCTAssertEqual(segment.dataMethod, .bundled)
        XCTAssertEqual(segment.dayKey, "2026-12-29")
    }

    // MARK: - Поиск по встроенному снимку

    private func makeScenarioQuery() -> SearchQuery {
        SearchQuery(
            originStationID: "svetlogorsk",
            destinationStationID: "gomel",
            outboundDate: TestTime.minsk("2026-12-29"),
            returnDate: TestTime.minsk("2026-12-30")
        )
    }

    func testDirectTrainsFromBundledSnapshot() throws {
        let snapshot = BundledResources.loadSnapshot()
        var query = makeScenarioQuery()
        query.transferHub = .directOnly

        let result = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(result.outboundLegsCount, 2)
        XCTAssertEqual(result.inboundLegsCount, 2)
        XCTAssertEqual(result.options.count, 4)
        XCTAssertTrue(result.notes.isEmpty)

        let combinations = result.options.map { option in
            "\(option.outbound.map(\.trainNumber).joined(separator: "+"))=>\(option.inbound.map(\.trainNumber).joined(separator: "+"))"
        }
        XCTAssertEqual(combinations, ["622Б=>621Б", "605Б=>621Б", "622Б=>603Б", "605Б=>603Б"])
        XCTAssertEqual(cents(result.options), [2434, 2434, 2958, 2958])
        XCTAssertEqual(result.options.map(\.totalTravelMinutes), [423, 512, 520, 609])
        XCTAssertEqual(result.options.map(\.cityStayMinutes), [2321, 2410, 2205, 2294])
        XCTAssertTrue(result.options.allSatisfy { $0.transferCount == 0 && $0.dataStatus == .manual })
        XCTAssertTrue(result.options.allSatisfy { $0.dataMethods == [.bundled] })

        let first = try XCTUnwrap(result.options.first)
        XCTAssertEqual(first.outbound.map(\.trainNumber), ["622Б"])
        XCTAssertEqual(first.inbound.map(\.trainNumber), ["621Б"])
        XCTAssertEqual(first.outboundDeparture, TestTime.minsk("2026-12-29", 4, 17))
        XCTAssertEqual(first.outboundArrival, TestTime.minsk("2026-12-29", 7, 29))
        XCTAssertEqual(first.returnDeparture, TestTime.minsk("2026-12-30", 22, 10))
        XCTAssertEqual(first.returnArrival, TestTime.minsk("2026-12-31", 2, 1))
        XCTAssertEqual(first.allSegments.map(\.trainType), [.interregionalEconomy, .interregionalEconomy])
        XCTAssertTrue(first.hasConfirmedSeatsForAllSegments)
        XCTAssertNotNil(first.fetchedAt)
        XCTAssertNil(first.note)
    }

    func testAnyHubSearchFromBundledSnapshotKeepsHonestData() {
        let snapshot = BundledResources.loadSnapshot()
        let result = RouteSearchService.search(snapshot: snapshot, query: makeScenarioQuery())

        XCTAssertEqual(result.outboundLegsCount, 113)
        XCTAssertEqual(result.inboundLegsCount, 87)
        XCTAssertEqual(result.options.count, 600, "Поиск ограничен 600 вариантами")
        XCTAssertTrue(result.notes.isEmpty)
        XCTAssertEqual(Set(result.options.map(\.id)).count, 600, "Идентификаторы вариантов уникальны")
        XCTAssertTrue(result.options.allSatisfy { $0.dataStatus == .manual })
        XCTAssertTrue(result.options.allSatisfy { $0.dataMethods == [.bundled] })
        XCTAssertTrue(result.options.allSatisfy { $0.outbound.first?.dayKey == "2026-12-29" })
        XCTAssertTrue(result.options.allSatisfy { $0.inbound.first?.dayKey == "2026-12-30" })
        XCTAssertTrue(result.options.allSatisfy { $0.outboundDeparture < $0.outboundArrival })
        XCTAssertTrue(result.options.allSatisfy { $0.outboundArrival <= $0.returnDeparture })
        XCTAssertTrue(result.options.allSatisfy { $0.returnDeparture < $0.returnArrival })
        XCTAssertTrue(result.options.allSatisfy { ($0.pricedTotal ?? 0) > 0 })
        XCTAssertTrue(result.options.contains { $0.transferCount == 0 }, "Прямые варианты входят в общую выдачу")
        XCTAssertTrue(result.options.contains { $0.transferCount > 0 }, "Варианты с пересадками тоже присутствуют")
    }

    func testTransferHubSearchUsesOnlyRequestedHub() {
        let snapshot = BundledResources.loadSnapshot()
        var query = makeScenarioQuery()

        query.transferHub = .zhlobin
        let zhlobin = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(zhlobin.outboundLegsCount, 87)
        XCTAssertEqual(zhlobin.inboundLegsCount, 69)
        XCTAssertEqual(zhlobin.options.count, 600)
        XCTAssertTrue(zhlobin.options.allSatisfy { $0.outbound.count == 2 && $0.inbound.count == 2 })
        XCTAssertTrue(zhlobin.options.allSatisfy { $0.transferStationIDs == ["zhlobin", "zhlobin"] })
        XCTAssertTrue(zhlobin.options.allSatisfy { $0.outboundTransferStationID == "zhlobin" })
        XCTAssertTrue(zhlobin.options.allSatisfy { $0.inboundTransferStationID == "zhlobin" })
        XCTAssertTrue(zhlobin.options.allSatisfy { ($0.minimumLayoverMinutes ?? 0) >= 20 })
        XCTAssertTrue(zhlobin.options.allSatisfy { $0.transferRisk(minimumMinutes: 20) == .comfortable })

        query.transferHub = .kalinkovichi
        let kalinkovichi = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(kalinkovichi.outboundLegsCount, 24)
        XCTAssertEqual(kalinkovichi.inboundLegsCount, 16)
        XCTAssertEqual(kalinkovichi.options.count, 384)
        XCTAssertTrue(kalinkovichi.options.allSatisfy { $0.outbound.count == 2 && $0.inbound.count == 2 })
        XCTAssertTrue(kalinkovichi.options.allSatisfy { $0.transferStationIDs == ["kalinkovichi", "kalinkovichi"] })
        XCTAssertTrue(kalinkovichi.options.allSatisfy { ($0.minimumLayoverMinutes ?? 0) >= 20 })
        XCTAssertTrue(kalinkovichi.options.allSatisfy { $0.dataStatus == .manual })
    }

    func testDatesOutsideSnapshotReturnHonestEmptyResult() {
        let snapshot = BundledResources.loadSnapshot()
        let query = SearchQuery(
            originStationID: "svetlogorsk",
            destinationStationID: "gomel",
            outboundDate: TestTime.minsk("2026-12-28"),
            returnDate: TestTime.minsk("2026-12-31")
        )

        let result = RouteSearchService.search(snapshot: snapshot, query: query)
        XCTAssertEqual(result.outboundLegsCount, 0)
        XCTAssertEqual(result.inboundLegsCount, 0)
        XCTAssertTrue(result.options.isEmpty)
        XCTAssertTrue(result.isEmpty)

        let outboundDay = DateFormatters.dayShort.string(from: TestTime.minsk("2026-12-28"))
        let returnDay = DateFormatters.dayShort.string(from: TestTime.minsk("2026-12-31"))
        XCTAssertEqual(result.notes, [
            "На \(outboundDay) нет подходящих поездов туда.",
            "На \(returnDay) нет подходящих обратных поездов."
        ])
    }
}

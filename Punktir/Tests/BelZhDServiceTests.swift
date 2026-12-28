import XCTest
@testable import Punktir

/// Подставной загрузчик вместо WKWebView: позволяет проверить логику запросов,
/// частичных отказов и честной обработки проверки браузера без сети.
private final class StubScheduleLoader: ScheduleWebLoading {
    var handler: (RouteFetchRequest) -> RawParsedPage?

    init(handler: @escaping (RouteFetchRequest) -> RawParsedPage?) {
        self.handler = handler
    }

    func fetchRoutePages(_ requests: [RouteFetchRequest]) async throws -> [RawParsedPage] {
        requests.compactMap(handler)
    }

    func clearWebsiteData() async {}
}

@MainActor
final class BelZhDServiceTests: XCTestCase {
    private var origin: Station { makeCoreStations()[0] }
    private var destination: Station { makeCoreStations()[3] }
    private var hubs: [Station] { Array(makeCoreStations()[1...2]) }

    // MARK: - Построение запросов

    func testMakeRequestsBuildsDirectAndHubPairsForBothDays() {
        let requests = BelZhDService.makeRequests(
            origin: origin,
            destination: destination,
            outboundDate: TestTime.minsk("2026-12-29"),
            returnDate: TestTime.minsk("2026-12-30"),
            hubs: hubs
        )
        // На каждый день: прямая туда, 2 плеча через каждый из 2 узлов, прямая обратно,
        // 2 плеча обратно через каждый узел = 6 запросов. Дней два.
        XCTAssertEqual(requests.count, 12)
        XCTAssertEqual(Set(requests.map(\.id)).count, 12)
        XCTAssertEqual(Set(requests.map(\.dayKey)), ["2026-12-29", "2026-12-30"])

        let keys = Set(requests.map { "\($0.dayKey)|\($0.fromStationID)|\($0.toStationID)" })
        XCTAssertTrue(keys.contains("2026-12-29|svetlogorsk|gomel"))
        XCTAssertTrue(keys.contains("2026-12-29|svetlogorsk|zhlobin"))
        XCTAssertTrue(keys.contains("2026-12-29|zhlobin|gomel"))
        XCTAssertTrue(keys.contains("2026-12-29|svetlogorsk|kalinkovichi"))
        XCTAssertTrue(keys.contains("2026-12-29|kalinkovichi|gomel"))
        XCTAssertTrue(keys.contains("2026-12-29|gomel|svetlogorsk"))
        XCTAssertTrue(keys.contains("2026-12-29|gomel|zhlobin"))
        XCTAssertTrue(keys.contains("2026-12-29|zhlobin|svetlogorsk"))
        XCTAssertTrue(keys.contains("2026-12-30|svetlogorsk|gomel"))
        XCTAssertTrue(keys.contains("2026-12-30|gomel|svetlogorsk"))

        for request in requests {
            XCTAssertFalse(request.fromStationID == request.toStationID)
            XCTAssertFalse(request.fromExpressCode.isEmpty)
            XCTAssertFalse(request.toExpressCode.isEmpty)
            let components = URLComponents(url: request.url, resolvingAgainstBaseURL: false)
            XCTAssertEqual(components?.scheme, "https")
            XCTAssertEqual(components?.host, "pass.rw.by")
            XCTAssertEqual(components?.path, "/ru/route/")
            let items = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(items["date"], request.dayKey)
            XCTAssertEqual(items["from_exp"], request.fromExpressCode)
            XCTAssertEqual(items["to_exp"], request.toExpressCode)
            XCTAssertEqual(items["from"], request.fromName)
            XCTAssertEqual(items["to"], request.toName)
        }
    }

    func testMakeRequestsDeduplicatesSameDayAndSkipsOriginDestinationAsHubs() {
        let stations = makeCoreStations()
        var withoutCode = stations[2]
        withoutCode.expressCode = ""
        let sameDay = TestTime.minsk("2026-12-29")
        let requests = BelZhDService.makeRequests(
            origin: origin,
            destination: destination,
            outboundDate: sameDay,
            returnDate: sameDay,
            hubs: [origin, destination, stations[1], withoutCode]
        )
        // Один день, только один пригодный узел (Жлобин): 6 запросов.
        XCTAssertEqual(requests.count, 6)
        XCTAssertEqual(Set(requests.map(\.dayKey)), ["2026-12-29"])
        XCTAssertFalse(requests.contains { $0.fromStationID == "svetlogorsk" && $0.toStationID == "svetlogorsk" })
        XCTAssertFalse(requests.contains { $0.fromStationID == "gomel" && $0.toStationID == "gomel" })
        XCTAssertFalse(requests.contains { $0.fromStationID == "kalinkovichi" || $0.toStationID == "kalinkovichi" })
    }

    func testMakeRequestsReturnsEmptyWithoutCodesOrWithSameStation() {
        let stations = makeCoreStations()
        var originWithoutCode = origin
        originWithoutCode.expressCode = ""
        XCTAssertTrue(BelZhDService.makeRequests(
            origin: originWithoutCode,
            destination: destination,
            outboundDate: TestTime.minsk("2026-12-29"),
            returnDate: TestTime.minsk("2026-12-30"),
            hubs: hubs
        ).isEmpty)
        XCTAssertTrue(BelZhDService.makeRequests(
            origin: origin,
            destination: origin,
            outboundDate: TestTime.minsk("2026-12-29"),
            returnDate: TestTime.minsk("2026-12-30"),
            hubs: hubs
        ).isEmpty)

        let url = BelZhDService.routeURL(from: origin, to: destination, dayKey: "2026-12-29")
        let components = URLComponents(url: url!, resolvingAgainstBaseURL: false)
        let items = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["from"], origin.name)
        XCTAssertEqual(items["from_exp"], "2100217")
        XCTAssertEqual(items["from_esr"], "")
        XCTAssertEqual(items["to"], destination.name)
        XCTAssertEqual(items["to_exp"], "2100100")
        XCTAssertEqual(items["to_esr"], "")
        XCTAssertEqual(items["date"], "2026-12-29")
    }

    // MARK: - Загрузка через подставной загрузчик

    func testFetchScheduleMarksPartialFailureAndKeepsChallengeFlag() async throws {
        let loader = StubScheduleLoader { request in
            if request.fromStationID == "svetlogorsk", request.toStationID == "gomel", request.dayKey == "2026-12-29" {
                return makeRawPage(
                    id: request.id,
                    rows: [makeRawRow(number: "642", fares: [makeRawFare(price: 8.42)])]
                )
            }
            if request.fromStationID == "svetlogorsk", request.toStationID == "zhlobin" {
                return makeRawPage(id: request.id, rows: [], challenge: true)
            }
            // Остальные страницы как будто не вернулись вовсе.
            return nil
        }
        let service = BelZhDService(loader: loader)
        let fetchedAt = TestTime.minsk("2026-12-28", 10, 0)
        let result = try await service.fetchSchedule(
            origin: origin,
            destination: destination,
            outboundDate: TestTime.minsk("2026-12-29"),
            returnDate: TestTime.minsk("2026-12-30"),
            hubs: hubs,
            fetchedAt: fetchedAt
        )

        XCTAssertEqual(result.segments.count, 1)
        XCTAssertEqual(result.segments.first?.trainNumber, "642")
        XCTAssertEqual(result.segments.first?.dataStatus, .live)
        XCTAssertEqual(result.segments.first?.dataMethod, .web)
        XCTAssertEqual(result.segments.first?.fetchedAt, fetchedAt)
        XCTAssertEqual(result.attemptedPairs, 12)
        XCTAssertEqual(result.succeededPairs, 1)
        XCTAssertEqual(result.failedPairs, 11)
        XCTAssertEqual(result.attemptedPairKeys.count, 12)
        XCTAssertEqual(result.successfulPairKeys, [pairKey(for: try XCTUnwrap(result.segments.first))])
        XCTAssertTrue(result.anyChallenge)
        XCTAssertEqual(result.fetchedAt, fetchedAt)
        XCTAssertEqual(result.errors.count, 11)
        XCTAssertTrue(result.errors.contains { $0.contains("проверку браузера") })
        XCTAssertTrue(result.errors.contains { $0.contains("страница не загружена") })
    }

    func testFetchScheduleWithOnlyChallengesThrowsVerificationRequired() async {
        let loader = StubScheduleLoader { request in
            makeRawPage(id: request.id, rows: [], challenge: true)
        }
        let service = BelZhDService(loader: loader)
        do {
            _ = try await service.fetchSchedule(
                origin: origin,
                destination: destination,
                outboundDate: TestTime.minsk("2026-12-29"),
                returnDate: TestTime.minsk("2026-12-30"),
                hubs: hubs
            )
            XCTFail("Ожидалась ошибка проверки браузера")
        } catch {
            guard case BelZhDError.verificationRequired = error else {
                return XCTFail("Ожидалась verificationRequired, получено: \(error)")
            }
        }
    }

    func testFetchScheduleTreatsEmptySuccessfulPagesAsLiveAndHonest() async throws {
        // Все страницы успешно отдают пустой список поездов: это честный live-ответ
        // «поездов нет», а не ошибка и не выдуманные сегменты.
        let loader = StubScheduleLoader { request in
            makeRawPage(id: request.id, rows: [], notFound: true)
        }
        let service = BelZhDService(loader: loader)
        let result = try await service.fetchSchedule(
            origin: origin,
            destination: destination,
            outboundDate: TestTime.minsk("2026-12-29"),
            returnDate: TestTime.minsk("2026-12-30"),
            hubs: hubs
        )
        XCTAssertTrue(result.segments.isEmpty)
        XCTAssertEqual(result.attemptedPairs, 12)
        XCTAssertEqual(result.succeededPairs, 12)
        XCTAssertEqual(result.failedPairs, 0)
        XCTAssertEqual(result.successfulPairKeys.count, 12)
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertFalse(result.anyChallenge)
    }

    func testFetchScheduleWithoutMatchingCodesThrowsNoStationsConfigured() async {
        var broken = origin
        broken.expressCode = ""
        let loader = StubScheduleLoader { _ in nil }
        let service = BelZhDService(loader: loader)
        do {
            _ = try await service.fetchSchedule(
                origin: broken,
                destination: destination,
                outboundDate: TestTime.minsk("2026-12-29"),
                returnDate: TestTime.minsk("2026-12-30"),
                hubs: hubs
            )
            XCTFail("Ожидалась ошибка noStationsConfigured")
        } catch {
            guard case BelZhDError.noStationsConfigured = error else {
                return XCTFail("Ожидалась noStationsConfigured, получено: \(error)")
            }
        }
    }

    func testFetchScheduleWithAllTransportErrorsThrowsAllPairsFailed() async {
        let loader = StubScheduleLoader { request in
            makeRawPage(id: request.id, rows: [], status: 500, message: "Нет соединения")
        }
        let service = BelZhDService(loader: loader)
        do {
            _ = try await service.fetchSchedule(
                origin: origin,
                destination: destination,
                outboundDate: TestTime.minsk("2026-12-29"),
                returnDate: TestTime.minsk("2026-12-30"),
                hubs: hubs
            )
            XCTFail("Ожидалась ошибка allPairsFailed")
        } catch {
            guard case BelZhDError.allPairsFailed(let details) = error else {
                return XCTFail("Ожидалась allPairsFailed, получено: \(error)")
            }
            XCTAssertEqual(details.count, 12)
            XCTAssertTrue(details.allSatisfy { $0.contains("Нет соединения") })
        }
    }
}

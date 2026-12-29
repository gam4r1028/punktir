import XCTest
@testable import Punktir

final class StationLookupServiceTests: XCTestCase {
    func testDecodesTheOfficialStationSearchContractAndKeepsCityAndStationSeparate() throws {
        // Fields and values observed in the public response on 2026-12-29.
        let json = #"[{"value":"Минск","exp":"2100000","ecp":"140210","label_tail":"Беларусь"},{"value":"Минск-Пассажирский","exp":"2100001","ecp":"140210","label_tail":"г. Минск, Беларусь"}]"#
        let rows = try StationLookupService.decode(Data(json.utf8))
        XCTAssertEqual(rows.map(\.name), ["Минск", "Минск-Пассажирский"])
        XCTAssertEqual(Set(rows.map(\.id)).count, 2)
        XCTAssertEqual(rows[1].esrCode, "140210")
    }

    func testStationsWithoutAnExpressCodeCanUseESR() throws {
        let json = #"[{"value":"Остановка","exp":null,"ecp":"012345"}]"#
        let rows = try StationLookupService.decode(Data(json.utf8))
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].esrCode, "012345")
        XCTAssertEqual(rows[0].expressCode, "")
    }

    func testQueryUsesTheObservedEndpointAndEscapesUserInput() throws {
        let url = try XCTUnwrap(StationLookupService.url(for: "Минск & Гомель"))
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.path, "/ru/ajax/autocomplete/search/")
        XCTAssertEqual(parts.queryItems, [URLQueryItem(name: "term", value: "Минск & Гомель")])
    }

    func testESRRouteIdentityCannotAcceptAnotherStation() {
        var request = makeFetchRequest(dayKey: "2026-12-30")
        request = RouteFetchRequest(id: request.id, fromStationID: request.fromStationID,
            toStationID: request.toStationID, dayKey: request.dayKey, fromName: request.fromName,
            toName: request.toName, fromExpressCode: "", toExpressCode: "2100100", url: request.url,
            fromESRCode: "012345")
        XCTAssertTrue(RoutePageIdentity.matches("https://pass.rw.by/ru/route/?from_esr=012345&to_exp=2100100&date=2026-12-30", request: request))
        XCTAssertFalse(RoutePageIdentity.matches("https://pass.rw.by/ru/route/?from_esr=012346&to_exp=2100100&date=2026-12-30", request: request))
    }
}

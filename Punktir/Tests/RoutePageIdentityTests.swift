import XCTest
@testable import Punktir

final class RoutePageIdentityTests: XCTestCase {
    func testRequiresTheExactDayAndBothStationCodes() {
        let request = makeFetchRequest(dayKey: "2026-12-30")
        let base = "https://pass.rw.by/ru/route/?from_exp=2100217&to_exp=2100100&date="
        XCTAssertTrue(RoutePageIdentity.matches(base + "2026-12-30", request: request))
        XCTAssertFalse(RoutePageIdentity.matches(base + "2026-12-29", request: request))
        XCTAssertFalse(RoutePageIdentity.matches(base + "2026-12-30&date=2026-12-29", request: request))
        XCTAssertFalse(RoutePageIdentity.matches("https://pass.rw.by/ru/route/?date=2026-12-30", request: request))
        XCTAssertFalse(RoutePageIdentity.matches(base.replacingOccurrences(of: "2100100", with: "2100080") + "2026-12-30", request: request))
        XCTAssertFalse(RoutePageIdentity.matches(base.replacingOccurrences(of: "pass.rw.by", with: "example.com") + "2026-12-30", request: request))
    }

    func testInitialTripIsAOneDayTripOnDecember30() {
        let dates = DefaultTripFactory.suggestedDates(now: TestTime.minsk("2026-12-29", 12))
        XCTAssertEqual(BelarusTime.dayKey(dates.outbound), "2026-12-30")
        XCTAssertEqual(dates.outbound, dates.returnDate)
    }

    func testFutureTripsAlsoDefaultToTheSameDay() {
        let dates = DefaultTripFactory.suggestedDates(now: TestTime.minsk("2027-01-05", 12))
        XCTAssertEqual(BelarusTime.dayKey(dates.outbound), "2027-01-06")
        XCTAssertEqual(dates.outbound, dates.returnDate)
    }

    func testUnrecognisedPageCannotEraseCachedSchedule() {
        XCTAssertThrowsError(try BelZhDParser.segments(from: makeRawPage(rows: []), request: makeFetchRequest()))
        XCTAssertNoThrow(try BelZhDParser.segments(from: makeRawPage(rows: [], notFound: true), request: makeFetchRequest()))
    }
}

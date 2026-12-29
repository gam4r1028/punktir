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

    func testActivityBecomesStaleExactlyWhenDepartureWarningChanges() {
        let route = makeDirectRoute()
        let trip = makeTrip(route: route, ticketPurchased: true, phase: .preparation)
        let now = route.outboundDeparture.addingTimeInterval(-65 * 60)
        XCTAssertEqual(TripActivityContentBuilder.staleDate(for: trip, now: now),
                       route.outboundDeparture.addingTimeInterval(-60 * 60))
    }

    func testAnArbitraryStationCanBeUsedAsATransferHub() {
        let first = makeSegment(id: "a", number: "1", from: "alpha", to: "new-hub",
                                dayKey: "2026-12-30", departureHour: 8, departureMinute: 0,
                                durationMinutes: 45)
        let second = makeSegment(id: "b", number: "2", from: "new-hub", to: "omega",
                                 dayKey: "2026-12-30", departureHour: 9, departureMinute: 15,
                                 durationMinutes: 60)
        let legs = RouteSearchService.buildLegs(segments: [first, second], origin: "alpha", destination: "omega",
                                               dayKey: "2026-12-30", hub: .any, minTransferMinutes: 20)
        XCTAssertEqual(legs.count, 1)
        XCTAssertEqual(legs.first?.map(\.id), ["a", "b"])
    }
}

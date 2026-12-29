import XCTest
@testable import Punktir

final class ScheduleDataPolicyTests: XCTestCase {
    func testOldBundledAndUnversionedSnapshotsAreNeverShownAsSearchResults() {
        XCTAssertNil(ScheduleDataPolicy.restore(BundledResources.loadSnapshot()))
        XCTAssertTrue(ScheduleDataPolicy.empty.segments.isEmpty)
        XCTAssertEqual(ScheduleDataPolicy.empty.status, .unavailable)
    }

    func testOnlyCurrentWebResultsCanBecomeAnOfflineCache() {
        let manual = makeDirectRoute().outbound[0]
        var online = manual
        online.id = "verified-web"
        online.dataMethod = .web
        online.dataStatus = .live
        var snapshot = makeSnapshot(segments: [manual, online], status: .live, method: .web)
        snapshot.parserRevision = ScheduleDataPolicy.parserRevision
        let restored = ScheduleDataPolicy.restore(snapshot)
        XCTAssertEqual(restored?.segments.map(\.id), ["verified-web"])
        XCTAssertEqual(restored?.segments.first?.dataStatus, .cached)
    }

    func testConflictingArrivalAndDurationCannotInventAnArrivalTime() {
        let row = makeRawRow(dep: "06:45", arr: "07:50", durationMin: 120)
        XCTAssertThrowsError(try BelZhDParser.segments(from: makeRawPage(rows: [row]), request: makeFetchRequest()))
    }
}

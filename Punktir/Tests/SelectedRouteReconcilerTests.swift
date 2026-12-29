import XCTest
@testable import Punktir

final class SelectedRouteReconcilerTests: XCTestCase {
    func testFreshTimesUpdateSelectedRouteWithoutChangingIdentity() {
        let route = makeDirectRoute(dataStatus: .live, dataMethod: .web)
        var changed = route.outbound[0]
        changed.departure = changed.departure.addingTimeInterval(600)
        changed.arrival = changed.arrival.addingTimeInterval(600)
        let key = pairKey(for: changed)
        let fetch = makeFetchResult(segments: [changed], attempted: [key], succeeded: [key])
        let result = SelectedRouteReconciler.reconcile(route, with: fetch, minimumTransferMinutes: 20)
        XCTAssertEqual(result.route.id, route.id)
        XCTAssertEqual(result.route.outbound[0].departure, changed.departure)
        XCTAssertNotNil(result.warning)
    }

    func testMissingSelectedTrainIsPreservedAsCacheWithAWarning() {
        let route = makeDirectRoute(dataStatus: .live, dataMethod: .web)
        let key = pairKey(for: route.outbound[0])
        let fetch = makeFetchResult(segments: [], attempted: [key], succeeded: [key])
        let result = SelectedRouteReconciler.reconcile(route, with: fetch, minimumTransferMinutes: 20)
        XCTAssertEqual(result.route.outbound[0].dataStatus, .cached)
        XCTAssertEqual(result.route.outbound[0].departure, route.outboundDeparture)
        XCTAssertNotNil(result.warning)
    }

    func testBrokenConnectionDoesNotSilentlyMoveThePassengerToAnImpossibleItinerary() {
        let route = makeTransferRoute(dataStatus: .live, dataMethod: .web)
        var changed = route.outbound[0]
        changed.arrival = route.outbound[1].departure.addingTimeInterval(60)
        let key = pairKey(for: changed)
        let fetch = makeFetchResult(segments: [changed], attempted: [key], succeeded: [key])
        let result = SelectedRouteReconciler.reconcile(route, with: fetch, minimumTransferMinutes: 20)
        XCTAssertEqual(result.route.outbound[0].arrival, route.outbound[0].arrival)
        XCTAssertEqual(result.route.outbound[0].dataStatus, .cached)
        XCTAssertNotNil(result.warning)
    }
}

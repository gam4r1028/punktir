import XCTest
import CoreLocation
@testable import Punktir

final class WalkPlanAndLocationTests: XCTestCase {
    // MARK: - Геометрия

    func testGeoMathDistanceIsCloseToCoreLocation() {
        let a = CLLocationCoordinate2D(latitude: 52.4307, longitude: 30.9908)
        let b = CLLocationCoordinate2D(latitude: 52.4407, longitude: 31.0008)
        let haversine = GeoMath.distanceMeters(from: a, to: b)
        let coreLocation = CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))

        XCTAssertGreaterThan(haversine, 1000)
        XCTAssertLessThan(haversine, 1600)
        XCTAssertEqual(haversine, coreLocation, accuracy: coreLocation * 0.01, "Гаверсинус и эллипсоид WGS84 расходятся меньше чем на 1%")

        XCTAssertEqual(GeoMath.distanceMeters(from: a, to: a), 0, accuracy: 0.0001)
        let aLocation = CLLocation(latitude: a.latitude, longitude: a.longitude)
        let bLocation = CLLocation(latitude: b.latitude, longitude: b.longitude)
        XCTAssertEqual(GeoMath.distanceMeters(from: aLocation, to: bLocation), haversine, accuracy: 0.0001)

        // Один градус широты по большому кругу при R = 6 371 000 м.
        let oneDegree = GeoMath.distanceMeters(
            from: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            to: CLLocationCoordinate2D(latitude: 1, longitude: 0)
        )
        XCTAssertEqual(oneDegree, 111_194.93, accuracy: 1)
    }

    func testProjectionFractionClampsAndHandlesDegenerateSegment() {
        let a = CLLocationCoordinate2D(latitude: 52.0, longitude: 30.0)
        let b = CLLocationCoordinate2D(latitude: 52.0, longitude: 30.01)

        XCTAssertEqual(GeoMath.projectionFraction(point: a, from: a, to: b), 0, accuracy: 1e-9)
        XCTAssertEqual(GeoMath.projectionFraction(point: b, from: a, to: b), 1, accuracy: 1e-9)
        XCTAssertEqual(
            GeoMath.projectionFraction(point: CLLocationCoordinate2D(latitude: 52.0, longitude: 30.005), from: a, to: b),
            0.5,
            accuracy: 1e-9
        )
        // Точка вне отрезка ограничивается диапазоном 0…1.
        XCTAssertEqual(
            GeoMath.projectionFraction(point: CLLocationCoordinate2D(latitude: 52.0, longitude: 30.02), from: a, to: b),
            1,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            GeoMath.projectionFraction(point: CLLocationCoordinate2D(latitude: 52.0, longitude: 29.99), from: a, to: b),
            0,
            accuracy: 1e-9
        )
        // Смещение перпендикулярно отрезку не меняет долю проекции.
        XCTAssertEqual(
            GeoMath.projectionFraction(point: CLLocationCoordinate2D(latitude: 52.001, longitude: 30.005), from: a, to: b),
            0.5,
            accuracy: 1e-9
        )
        XCTAssertEqual(GeoMath.projectionFraction(point: a, from: a, to: a), 0, accuracy: 1e-12)

        // Диагональный отрезок: доля растёт от начала к концу.
        let c = CLLocationCoordinate2D(latitude: 52.0, longitude: 30.0)
        let d = CLLocationCoordinate2D(latitude: 52.01, longitude: 30.01)
        let quarter = GeoMath.projectionFraction(point: CLLocationCoordinate2D(latitude: 52.0025, longitude: 30.0025), from: c, to: d)
        XCTAssertEqual(quarter, 0.25, accuracy: 1e-6)
    }

    func testFormatDistance() {
        XCTAssertEqual(GeoMath.formatDistance(0), "0 м")
        XCTAssertEqual(GeoMath.formatDistance(42), "40 м")
        XCTAssertEqual(GeoMath.formatDistance(46), "50 м")
        XCTAssertEqual(GeoMath.formatDistance(150), "150 м")
        XCTAssertEqual(GeoMath.formatDistance(1000), "1.0 км")
        XCTAssertEqual(GeoMath.formatDistance(1234), "1.2 км")
        XCTAssertEqual(GeoMath.formatDistance(10000), "10.0 км")
    }

    // MARK: - Пеший план

    private func makePark() -> Place {
        makePlace(id: "p1", name: "Парк", category: .park, latitude: 52.0, longitude: 30.0)
    }

    private func makeCafe() -> Place {
        makePlace(id: "p2", name: "Кафе", category: .cafe, latitude: 52.001, longitude: 30.0)
    }

    private func makeSight() -> Place {
        makePlace(id: "p3", name: "Дворец", category: .sight, latitude: 52.002, longitude: 30.0)
    }

    private func makeWalkStops() -> [WalkPlanStop] {
        [
            WalkPlanStop(place: makePark(), note: "", isVisited: false, sortOrder: 0),
            WalkPlanStop(place: makeCafe(), note: "Кофе", isVisited: true, sortOrder: 1),
            WalkPlanStop(place: makeSight(), note: "", isVisited: true, sortOrder: 2)
        ]
    }

    /// Расстояние между соседними точками плана (0.001° широты ≈ 111.195 м).
    private var meterPerStep: Double {
        GeoMath.distanceMeters(
            from: CLLocationCoordinate2D(latitude: 52.0, longitude: 30.0),
            to: CLLocationCoordinate2D(latitude: 52.001, longitude: 30.0)
        )
    }

    func testWalkPlanDistanceAndSummary() {
        let step = meterPerStep
        XCTAssertEqual(step, 111.195, accuracy: 0.05)

        let stops = makeWalkStops()
        XCTAssertEqual(WalkPlanCalculator.totalDistanceMeters(stops: stops), step * 2, accuracy: 0.01)

        let summary = WalkPlanCalculator.summary(stops: stops)
        XCTAssertEqual(summary.stopsCount, 3)
        XCTAssertEqual(summary.visitedCount, 2)
        XCTAssertEqual(summary.distanceMeters, step * 2, accuracy: 0.01)
        XCTAssertEqual(summary.estimatedMinutes, 3, "222 м при 4.5 км/ч ≈ 2.97 минуты")
        XCTAssertEqual(summary.distanceText, "220 м")
        XCTAssertEqual(summary.timeText, "3 мин")
    }

    func testWalkPlanSortsStopsBySortOrder() {
        let unsorted = [
            WalkPlanStop(place: makeSight(), isVisited: true, sortOrder: 2),
            WalkPlanStop(place: makePark(), isVisited: false, sortOrder: 0),
            WalkPlanStop(place: makeCafe(), isVisited: true, sortOrder: 1)
        ]
        XCTAssertEqual(WalkPlanCalculator.totalDistanceMeters(stops: unsorted), meterPerStep * 2, accuracy: 0.01)
        let summary = WalkPlanCalculator.summary(stops: unsorted)
        XCTAssertEqual(summary.stopsCount, 3)
        XCTAssertEqual(summary.visitedCount, 2)
        XCTAssertEqual(summary.estimatedMinutes, 3)
    }

    func testWalkPlanWithStartPoint() {
        let stops = makeWalkStops()
        let start = CLLocationCoordinate2D(latitude: 51.999, longitude: 30.0)

        let withStart = WalkPlanCalculator.summary(stops: stops, start: start)
        XCTAssertEqual(withStart.distanceMeters, meterPerStep * 3, accuracy: 0.05)
        XCTAssertEqual(withStart.estimatedMinutes, 4, "333.6 м при 4.5 км/ч ≈ 4.45 минуты")
        XCTAssertEqual(withStart.distanceText, "330 м")
        XCTAssertEqual(withStart.timeText, "4 мин")
        XCTAssertEqual(withStart.stopsCount, 3)
        XCTAssertEqual(withStart.visitedCount, 2)

        // Старт в первой точке плана не добавляет лишнего расстояния.
        let startAtFirst = CLLocationCoordinate2D(latitude: 52.0, longitude: 30.0)
        XCTAssertEqual(WalkPlanCalculator.totalDistanceMeters(stops: stops, start: startAtFirst), meterPerStep * 2, accuracy: 0.01)
    }

    func testEmptyAndSingleStopPlans() {
        XCTAssertEqual(WalkPlanCalculator.totalDistanceMeters(stops: []), 0)
        let empty = WalkPlanCalculator.summary(stops: [])
        XCTAssertEqual(empty.distanceMeters, 0)
        XCTAssertEqual(empty.estimatedMinutes, 0)
        XCTAssertEqual(empty.stopsCount, 0)
        XCTAssertEqual(empty.visitedCount, 0)
        XCTAssertEqual(empty.distanceText, "0 м")
        XCTAssertEqual(empty.timeText, "0 мин")

        let single = WalkPlanCalculator.summary(stops: [
            WalkPlanStop(place: makePlace(id: "solo", name: "Соло", category: .cafe, latitude: 52.0, longitude: 30.0))
        ])
        XCTAssertEqual(single.distanceMeters, 0)
        XCTAssertEqual(single.estimatedMinutes, 0)
        XCTAssertEqual(single.stopsCount, 1)
        XCTAssertEqual(single.visitedCount, 0)

        // Одна остановка без стартовой точки не даёт расстояния, со стартом — даёт.
        let fromStart = WalkPlanCalculator.totalDistanceMeters(
            stops: [WalkPlanStop(place: makeCafe())],
            start: CLLocationCoordinate2D(latitude: 52.0, longitude: 30.0)
        )
        XCTAssertEqual(fromStart, meterPerStep, accuracy: 0.01)
    }

    func testEstimatedMinutes() {
        XCTAssertEqual(WalkPlanCalculator.defaultSpeedKmh, 4.5)
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 0), 0)
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: -100), 0)
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 1000, speedKmh: 0), 0)
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 1000, speedKmh: -4.5), 0)
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 1), 1, "Минимум одна минута для ненулевого расстояния")
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 100), 1)
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 1000), 13, "1000 м при 4.5 км/ч ≈ 13.33 минуты")
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 4500), 60)
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 7500), 100)
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 1000, speedKmh: 5), 12)
        XCTAssertEqual(WalkPlanCalculator.estimatedMinutes(distanceMeters: 2000, speedKmh: 3), 40)
    }
}

import Foundation
import CoreLocation

enum GeoMath {
    static let earthRadius: Double = 6_371_000

    /// Расстояние по большому кругу (формула гаверсинуса), в метрах.
    static func distanceMeters(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> Double {
        let lat1 = start.latitude * .pi / 180
        let lat2 = end.latitude * .pi / 180
        let dLat = (end.latitude - start.latitude) * .pi / 180
        let dLon = (end.longitude - start.longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(1 - a))
        return earthRadius * c
    }

    static func distanceMeters(from start: CLLocation, to end: CLLocation) -> Double {
        distanceMeters(from: start.coordinate, to: end.coordinate)
    }

    /// Доля проекции точки на отрезок A–B в локальной равнопромежуточной проекции.
    /// Для городских расстояний погрешность пренебрежимо мала.
    static func projectionFraction(point: CLLocationCoordinate2D, from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let meanLat = ((a.latitude + b.latitude) / 2) * .pi / 180
        let xScale = cos(meanLat)
        let ax = a.longitude * xScale
        let ay = a.latitude
        let bx = b.longitude * xScale
        let by = b.latitude
        let px = point.longitude * xScale
        let py = point.latitude
        let dx = bx - ax
        let dy = by - ay
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return 0 }
        let t = ((px - ax) * dx + (py - ay) * dy) / lengthSquared
        return min(1, max(0, t))
    }

    static func formatDistance(_ meters: Double) -> String {
        if meters < 1000 {
            return "\(Int((meters / 10).rounded() * 10)) м"
        }
        return String(format: "%.1f км", meters / 1000)
    }
}

struct WalkPlanSummary: Equatable {
    var distanceMeters: Double
    var estimatedMinutes: Int
    var stopsCount: Int
    var visitedCount: Int

    var distanceText: String { GeoMath.formatDistance(distanceMeters) }
    var timeText: String { DurationFormat.short(minutes: estimatedMinutes) }
}

/// Оценка пешего плана по прямым расстояниям между остановками. Используется как
/// ориентир, пока MapKit не построил точные пешеходные маршруты.
enum WalkPlanCalculator {
    /// Средняя скорость спокойной городской прогулки.
    static let defaultSpeedKmh: Double = 4.5

    static func totalDistanceMeters(stops: [WalkPlanStop], start: CLLocationCoordinate2D? = nil) -> Double {
        let sorted = stops.sorted { $0.sortOrder < $1.sortOrder }
        guard !sorted.isEmpty else { return 0 }
        var total: Double = 0
        var previous: CLLocationCoordinate2D? = start
        for stop in sorted {
            if let previous {
                total += GeoMath.distanceMeters(from: previous, to: stop.coordinate)
            }
            previous = stop.coordinate
        }
        return total
    }

    static func estimatedMinutes(distanceMeters: Double, speedKmh: Double = defaultSpeedKmh) -> Int {
        guard distanceMeters > 0, speedKmh > 0 else { return 0 }
        let hours = (distanceMeters / 1000) / speedKmh
        return max(1, Int((hours * 60).rounded()))
    }

    static func summary(stops: [WalkPlanStop], start: CLLocationCoordinate2D? = nil) -> WalkPlanSummary {
        let sorted = stops.sorted { $0.sortOrder < $1.sortOrder }
        let distance = totalDistanceMeters(stops: sorted, start: start)
        return WalkPlanSummary(
            distanceMeters: distance,
            estimatedMinutes: estimatedMinutes(distanceMeters: distance),
            stopsCount: sorted.count,
            visitedCount: sorted.filter(\.isVisited).count
        )
    }
}

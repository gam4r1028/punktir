import Foundation
import CoreLocation

struct LocationMatch: Equatable {
    var nearestStationID: String
    var nearestStationName: String
    var nearestDistance: CLLocationDistance
    var legIndex: Int?
    var legOriginStationID: String?
    var legDestinationStationID: String?
    var nextStationID: String?
    var nextStationName: String?
    var distanceToNextStation: CLLocationDistance?
    var distanceFromLegLine: CLLocationDistance?
    var legProgress: Double?
    var isNearNextStation: Bool
}

/// Сопоставляет реальную геопозицию с маршрутом: ближайшая станция, текущий
/// сегмент, расстояние до следующей станции и приблизительный прогресс.
/// Не изменяет поездку и ничего не придумывает при отсутствии координат.
enum LocationMatchingService {
    static let nearStationRadius: CLLocationDistance = 2_000
    static let offRouteThreshold: CLLocationDistance = 5_000

    static func nearestStation(
        to location: CLLocation,
        stations: [Station]
    ) -> (station: Station, distance: CLLocationDistance)? {
        stations
            .filter { $0.hasValidCoordinate }
            .map { ($0, location.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))) }
            .min { $0.1 < $1.1 }
    }

    static func match(
        location: CLLocation,
        trip: Trip,
        stations: [Station],
        phase: TripPhase
    ) -> LocationMatch? {
        guard let route = trip.selectedRoute,
              let nearest = nearestStation(to: location, stations: stations) else { return nil }

        var result = LocationMatch(
            nearestStationID: nearest.station.id,
            nearestStationName: nearest.station.shortName,
            nearestDistance: nearest.distance,
            legIndex: nil,
            legOriginStationID: nil,
            legDestinationStationID: nil,
            nextStationID: nil,
            nextStationName: nil,
            distanceToNextStation: nil,
            distanceFromLegLine: nil,
            legProgress: nil,
            isNearNextStation: false
        )

        guard let legIndex = JourneyEngine.currentLegIndex(for: trip, phase: phase),
              route.allSegments.indices.contains(legIndex) else { return result }
        let leg = route.allSegments[legIndex]
        guard let fromStation = stations.first(where: { $0.id == leg.fromStationID }),
              let toStation = stations.first(where: { $0.id == leg.toStationID }),
              fromStation.hasValidCoordinate, toStation.hasValidCoordinate else { return result }

        let fromCoord = fromStation.coordinate
        let toCoord = toStation.coordinate
        let destinationLocation = CLLocation(latitude: toCoord.latitude, longitude: toCoord.longitude)
        let progress = GeoMath.projectionFraction(point: location.coordinate, from: fromCoord, to: toCoord)
        let projected = CLLocationCoordinate2D(
            latitude: fromCoord.latitude + (toCoord.latitude - fromCoord.latitude) * progress,
            longitude: fromCoord.longitude + (toCoord.longitude - fromCoord.longitude) * progress
        )
        let offLine = GeoMath.distanceMeters(from: location.coordinate, to: projected)
        let distanceToNext = location.distance(from: destinationLocation)

        result.legIndex = legIndex
        result.legOriginStationID = leg.fromStationID
        result.legDestinationStationID = leg.toStationID
        result.nextStationID = leg.toStationID
        result.nextStationName = toStation.shortName
        result.distanceToNextStation = distanceToNext
        result.distanceFromLegLine = offLine
        result.legProgress = progress
        result.isNearNextStation = distanceToNext <= nearStationRadius
        return result
    }
}

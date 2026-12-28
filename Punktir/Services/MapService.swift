import Foundation
import MapKit
import CoreLocation
import UIKit

struct WalkRoute: Identifiable, Equatable {
    var id: UUID = UUID()
    var distanceMeters: CLLocationDistance
    var expectedTravelTime: TimeInterval
    var coordinates: [CLLocationCoordinate2D]

    static func == (lhs: WalkRoute, rhs: WalkRoute) -> Bool {
        lhs.id == rhs.id
    }
}

struct PlaceSearchResult {
    var places: [Place]
    var errors: [String]
}

/// Единственный источник точек интереса и пешеходных маршрутов — MapKit.
/// Рейтинг, часы работы и фотографии не выдумываются: если MapKit их не
/// предоставляет, поля остаются пустыми, а интерфейс честно это показывает.
@MainActor
final class MapService {
    func search(category: PlaceCategory, center: CLLocationCoordinate2D, radius: CLLocationDistance = 3500) async throws -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = category.searchQuery
        request.region = MKCoordinateRegion(
            center: center,
            latitudinalMeters: max(500, radius * 2),
            longitudinalMeters: max(500, radius * 2)
        )
        let response = try await MKLocalSearch(request: request).start()
        return response.mapItems.compactMap { item in
            makePlace(from: item, category: category)
        }
    }

    func search(
        categories: [PlaceCategory],
        center: CLLocationCoordinate2D,
        radius: CLLocationDistance = 3500
    ) async -> PlaceSearchResult {
        var merged: [String: Place] = [:]
        var errors: [String] = []
        for category in categories {
            if Task.isCancelled { break }
            do {
                let places = try await search(category: category, center: center, radius: radius)
                for place in places where merged[place.id] == nil {
                    merged[place.id] = place
                }
            } catch {
                errors.append("\(category.title): \(error.localizedDescription)")
            }
        }
        return PlaceSearchResult(
            places: merged.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
            errors: errors
        )
    }

    func walkingRoute(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) async -> WalkRoute? {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = .walking
        request.requestsAlternateRoutes = false
        do {
            let response = try await MKDirections(request: request).calculate()
            guard let route = response.routes.first else { return nil }
            let polyline = route.polyline
            var coordinates = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: polyline.pointCount)
            polyline.getCoordinates(&coordinates, range: NSRange(location: 0, length: polyline.pointCount))
            return WalkRoute(
                distanceMeters: route.distance,
                expectedTravelTime: route.expectedTravelTime,
                coordinates: coordinates
            )
        } catch {
            return nil
        }
    }

    private func makePlace(from item: MKMapItem, category: PlaceCategory) -> Place? {
        let coordinate = item.placemark.coordinate
        let name = (item.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        let placemark = item.placemark
        let street = [placemark.thoroughfare, placemark.subThoroughfare].compactMap { $0 }.joined(separator: ", ")
        let addressParts = [street, placemark.locality].compactMap { $0 }.filter { !$0.isEmpty }
        let address = addressParts.isEmpty ? (placemark.title ?? "Адрес не указан в MapKit") : addressParts.joined(separator: ", ")
        let id = String(format: "%@|%.5f|%.5f", name.lowercased(), coordinate.latitude, coordinate.longitude)
        return Place(
            id: id,
            name: name,
            category: category,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            address: address,
            phone: item.phoneNumber,
            website: item.url?.absoluteString,
            rating: nil,
            openingHours: nil,
            note: ""
        )
    }

    // MARK: - External navigation

    static func externalMapsURL(latitude: Double, longitude: Double, name: String, app: NavigatorApp) -> URL? {
        let encodedName = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let destination = String(format: "%.6f,%.6f", latitude, longitude)
        switch app {
        case .apple:
            return URL(string: "http://maps.apple.com/?daddr=\(destination)&q=\(encodedName)&dirflg=w")
        case .google:
            let googleApp = URL(string: "comgooglemaps://?daddr=\(destination)&directionsmode=walking")
            if let googleApp, UIApplication.shared.canOpenURL(googleApp) {
                return googleApp
            }
            return URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(destination)&travelmode=walking")
        }
    }

    static func openDirections(latitude: Double, longitude: Double, name: String, app: NavigatorApp) {
        guard let url = externalMapsURL(latitude: latitude, longitude: longitude, name: name, app: app) else { return }
        UIApplication.shared.open(url)
    }
}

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
    /// Используем реальный результат MapKit; при неоднозначном названии
    /// координаты остаются неизвестными, а не берутся у произвольного города.
    static func coordinateForStation(named name: String) async -> CLLocationCoordinate2D? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = "\(name) железнодорожный вокзал"
        request.resultTypes = .pointOfInterest
        guard let response = try? await MKLocalSearch(request: request).start() else { return nil }
        func normalized(_ value: String) -> String {
            value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "ru_RU"))
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined()
        }
        let needle = normalized(name)
        let candidates = response.mapItems.filter { item in
            let label = normalized(item.name ?? "")
            let isStation = item.pointOfInterestCategory == .publicTransport
                || label.contains("вокзал") || label.contains("станция") || label.contains("station")
            return isStation && needle.count >= 4 && label.contains(needle)
        }
        guard candidates.count == 1 else { return nil }
        return candidates[0].placemark.coordinate
    }

    func search(
        category: PlaceCategory,
        center: CLLocationCoordinate2D,
        radius: CLLocationDistance = 3500,
        cityName: String? = nil
    ) async throws -> [Place] {
        var collected: [String: Place] = [:]
        // Сначала ищем с названием города. Если MapKit ничего не вернул,
        // повторяем базовый запрос и всё равно отсекаем всё за пределами радиуса.
        let queries = [category.searchQuery(city: cityName), category.searchQuery(city: nil)]
        var uniqueQueries: [String] = []
        for query in queries where !uniqueQueries.contains(query) {
            uniqueQueries.append(query)
        }
        var lastError: Error?
        for query in uniqueQueries {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = MKCoordinateRegion(
                center: center,
                latitudinalMeters: max(500, radius * 2.4),
                longitudinalMeters: max(500, radius * 2.4)
            )
            do {
                let response = try await MKLocalSearch(request: request).start()
                for item in response.mapItems {
                    guard let place = makePlace(from: item, category: category) else { continue }
                    guard GeoMath.distanceMeters(from: center, to: place.coordinate) <= radius else { continue }
                    if collected[place.id] == nil {
                        collected[place.id] = place
                    }
                }
                if !collected.isEmpty { break }
            } catch {
                lastError = error
            }
        }
        if collected.isEmpty, let lastError {
            throw lastError
        }
        return Self.sortedByDistance(Array(collected.values), from: center)
    }

    func search(
        categories: [PlaceCategory],
        center: CLLocationCoordinate2D,
        radius: CLLocationDistance = 3500,
        cityName: String? = nil
    ) async -> PlaceSearchResult {
        var merged: [String: Place] = [:]
        var errors: [String] = []
        for category in categories {
            if Task.isCancelled { break }
            do {
                let places = try await search(
                    category: category,
                    center: center,
                    radius: radius,
                    cityName: cityName
                )
                for place in places where merged[place.id] == nil {
                    // Один и тот же объект может прийти из разных запросов с
                    // чуть отличающимися координатами — сравниваем имя и близость.
                    let duplicate = merged.values.contains { existing in
                        existing.name.caseInsensitiveCompare(place.name) == .orderedSame
                            && GeoMath.distanceMeters(from: existing.coordinate, to: place.coordinate) < 80
                    }
                    if !duplicate {
                        merged[place.id] = place
                    }
                }
            } catch {
                errors.append("\(category.title): \(error.localizedDescription)")
            }
        }
        return PlaceSearchResult(
            places: Self.sortedByDistance(Array(merged.values), from: center),
            errors: errors
        )
    }

    /// Сортировка по удалённости от центра поиска (вокзала города назначения).
    static func sortedByDistance(_ places: [Place], from center: CLLocationCoordinate2D) -> [Place] {
        places.sorted { lhs, rhs in
            let dl = GeoMath.distanceMeters(from: center, to: lhs.coordinate)
            let dr = GeoMath.distanceMeters(from: center, to: rhs.coordinate)
            if abs(dl - dr) > 5 { return dl < dr }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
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

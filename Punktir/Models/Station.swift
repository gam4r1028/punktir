import Foundation
import CoreLocation

/// Железнодорожная станция. Коды `expressCode`/`esrCode` используются для запросов
/// к официальному сайту БелЖД, координаты — для карты и GPS-сопоставления.
struct Station: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var shortName: String
    var expressCode: String
    var esrCode: String?
    var latitude: Double
    var longitude: Double
    var city: String
    var isCustom: Bool

    init(
        id: String,
        name: String,
        shortName: String? = nil,
        expressCode: String,
        esrCode: String? = nil,
        latitude: Double,
        longitude: Double,
        city: String,
        isCustom: Bool = false
    ) {
        self.id = id
        self.name = name
        self.shortName = shortName ?? name
        self.expressCode = expressCode
        self.esrCode = esrCode
        self.latitude = latitude
        self.longitude = longitude
        self.city = city
        self.isCustom = isCustom
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var hasScheduleCode: Bool {
        !expressCode.isEmpty || !(esrCode ?? "").isEmpty
    }

    var hasValidCoordinate: Bool {
        (-90.0...90.0).contains(latitude) && (-180.0...180.0).contains(longitude)
            && !(latitude == 0 && longitude == 0)
    }

    var location: CLLocation? {
        guard hasValidCoordinate else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }
}

import Foundation
import CoreLocation

enum PlaceCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case mall
    case shop
    case gifts
    case cafe
    case restaurant
    case snack
    case park
    case sight
    case station
    case stop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mall: return "Торговые центры"
        case .shop: return "Магазины"
        case .gifts: return "Подарки"
        case .cafe: return "Кафе"
        case .restaurant: return "Рестораны"
        case .snack: return "Перекус"
        case .park: return "Парки"
        case .sight: return "Достопримечательности"
        case .station: return "Вокзал"
        case .stop: return "Остановки"
        }
    }

    var singularTitle: String {
        switch self {
        case .mall: return "Торговый центр"
        case .shop: return "Магазин"
        case .gifts: return "Магазин подарков"
        case .cafe: return "Кафе"
        case .restaurant: return "Ресторан"
        case .snack: return "Место для перекуса"
        case .park: return "Парк"
        case .sight: return "Достопримечательность"
        case .station: return "Вокзал"
        case .stop: return "Остановка"
        }
    }

    var icon: String {
        switch self {
        case .mall: return "bag.fill"
        case .shop: return "cart.fill"
        case .gifts: return "gift.fill"
        case .cafe: return "cup.and.saucer.fill"
        case .restaurant: return "fork.knife"
        case .snack: return "takeoutbag.and.cup.and.straw.fill"
        case .park: return "tree.fill"
        case .sight: return "building.columns.fill"
        case .station: return "tram.fill"
        case .stop: return "bus.fill"
        }
    }

    /// Базовый поисковый запрос для MapKit без привязки к городу.
    var baseSearchQuery: String {
        switch self {
        case .mall: return "торговый центр"
        case .shop: return "магазин"
        case .gifts: return "магазин подарков"
        case .cafe: return "кафе"
        case .restaurant: return "ресторан"
        case .snack: return "фастфуд"
        case .park: return "парк"
        case .sight: return "достопримечательности"
        case .station: return "железнодорожный вокзал"
        case .stop: return "остановка общественного транспорта"
        }
    }

    /// Поисковый запрос для MapKit с названием города: так MapKit ищет места
    /// именно рядом с вокзалом города назначения, а не по всей области.
    func searchQuery(city: String?) -> String {
        let trimmedCity = (city ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCity.isEmpty else { return baseSearchQuery }
        return "\(baseSearchQuery) \(trimmedCity)"
    }

    /// Совместимость: запрос без города.
    var searchQuery: String { baseSearchQuery }

    /// Категории, доступные в городском режиме (вокзал и остановки — отдельно).
    static let cityFilters: [PlaceCategory] = [.mall, .shop, .gifts, .cafe, .restaurant, .snack, .park, .sight, .station, .stop]
}

/// Реальная точка интереса, полученная из MapKit. Рейтинг, часы работы и фото
/// отсутствуют, если их не вернул источник — приложение не придумывает их.
struct Place: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var category: PlaceCategory
    var latitude: Double
    var longitude: Double
    var address: String
    var phone: String?
    var website: String?
    var rating: Double?
    var openingHours: String?
    var note: String

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }
}

/// Остановка прогулки — снимок выбранного места, чтобы план пережил перезапуск
/// и не зависел от повторного онлайн-поиска.
struct WalkPlanStop: Codable, Identifiable, Hashable {
    var id: UUID
    var placeID: String
    var name: String
    var category: PlaceCategory
    var latitude: Double
    var longitude: Double
    var address: String
    var note: String
    var isVisited: Bool
    var sortOrder: Int

    init(id: UUID = UUID(), place: Place, note: String = "", isVisited: Bool = false, sortOrder: Int = 0) {
        self.id = id
        self.placeID = place.id
        self.name = place.name
        self.category = place.category
        self.latitude = place.latitude
        self.longitude = place.longitude
        self.address = place.address
        self.note = note
        self.isVisited = isVisited
        self.sortOrder = sortOrder
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }
}

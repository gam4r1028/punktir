import Foundation

enum TrainType: String, Codable, CaseIterable, Identifiable, Hashable {
    case regionalEconomy
    case regionalBusiness
    case interregionalEconomy
    case interregionalBusiness
    case international
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .regionalEconomy: return "Региональный экономкласс"
        case .regionalBusiness: return "Региональный бизнес-класс"
        case .interregionalEconomy: return "Межрегиональный экономкласс"
        case .interregionalBusiness: return "Межрегиональный бизнес-класс"
        case .international: return "Международное сообщение"
        case .other: return "Другой тип"
        }
    }

    var shortTitle: String {
        switch self {
        case .regionalEconomy: return "Региональный"
        case .regionalBusiness: return "Рег. бизнес"
        case .interregionalEconomy: return "Межрегиональный"
        case .interregionalBusiness: return "Межрег. бизнес"
        case .international: return "Международный"
        case .other: return "Поезд"
        }
    }

    var icon: String {
        switch self {
        case .regionalEconomy, .regionalBusiness: return "tram.fill"
        case .interregionalEconomy, .interregionalBusiness: return "train.side.front.car"
        case .international: return "globe.europe.africa.fill"
        case .other: return "tram.tunnel.fill"
        }
    }

    /// Коды классов поездов, которые использует разметка pass.rw.by.
    static func from(siteCode: String) -> TrainType {
        switch siteCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "regional_economy": return .regionalEconomy
        case "regional_business": return .regionalBusiness
        case "interregional_economy": return .interregionalEconomy
        case "interregional_business": return .interregionalBusiness
        case "international", "mezhdunarodnye": return .international
        default: return .other
        }
    }
}

extension TrainType {
    /// В JSON встроенного снимка (`routes.json`) и в ответах pass.rw.by тип поезда
    /// записан кодом сайта (`interregional_economy`), а в сохранённом состоянии
    /// приложения и резервных копиях — значением `rawValue` (`interregionalEconomy`).
    /// Декодер принимает оба варианта, чтобы встроенное расписание никогда не
    /// отбрасывалось из-за формата записи типа поезда.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let value = TrainType(rawValue: raw) {
            self = value
        } else {
            self = TrainType.from(siteCode: raw)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

struct FareOption: Codable, Hashable, Identifiable {
    var id: String { "\(name)|\(price.map { String(format: "%.2f", $0) } ?? "na")|\(seats.map(String.init) ?? "na")|\(seatsKnown)" }
    var name: String
    var price: Double?
    var seats: Int?
    var seatsKnown: Bool
    var currency: String

    init(name: String, price: Double?, seats: Int?, seatsKnown: Bool, currency: String = "BYN") {
        self.name = name
        self.price = price
        self.seats = seats
        self.seatsKnown = seatsKnown
        self.currency = currency
    }

    var seatsDescription: String {
        guard seatsKnown else { return "наличие мест не предоставлено источником" }
        guard let seats, seats > 0 else { return "мест нет" }
        return "мест: \(seats)"
    }
}

/// Один сегмент поездки: поезд следует из станции A в станцию B в конкретный день.
/// Значения `departure`/`arrival` — абсолютные даты в часовом поясе Беларуси.
struct TrainSegment: Codable, Identifiable, Hashable {
    var id: String
    var trainNumber: String
    var title: String
    var fromStationID: String
    var toStationID: String
    var trainType: TrainType
    var departure: Date
    var arrival: Date
    var durationMinutes: Int
    var fares: [FareOption]
    var ticketSalesAllowed: Bool
    var daysDescription: String
    var dataStatus: DataStatus
    var dataMethod: DataOriginMethod
    var fetchedAt: Date?
    var sourceURL: String?

    var duration: TimeInterval { TimeInterval(durationMinutes * 60) }

    var pricedFares: [FareOption] {
        fares.filter {
            guard let price = $0.price, price.isFinite, price >= 0 else { return false }
            return !$0.seatsKnown || ($0.seats ?? 0) > 0
        }
    }

    var cheapestFare: FareOption? {
        pricedFares.filter { $0.currency.uppercased() == "BYN" }
            .min { ($0.price ?? .greatestFiniteMagnitude) < ($1.price ?? .greatestFiniteMagnitude) }
    }

    var minPrice: Double? { cheapestFare?.price }

    var hasConfirmedSeats: Bool {
        fares.contains { $0.seatsKnown && ($0.seats ?? 0) > 0 }
    }

    var seatsAreReported: Bool {
        fares.contains { $0.seatsKnown }
    }

    /// Региональные поезда продаются без указания количества мест: для них
    /// достаточным подтверждением считается разрешённая продажа и известная цена.
    var isAvailableForSale: Bool {
        guard ticketSalesAllowed, minPrice != nil else { return false }
        if seatsAreReported { return hasConfirmedSeats }
        return pricedFares.contains { $0.price != nil }
    }

    var availabilitySummary: String {
        if !isAvailableForSale {
            return fares.isEmpty ? "Стоимость и наличие мест не предоставлены" : "Нет доступных для покупки вариантов"
        }
        if !seatsAreReported {
            return "Продажа открыта; количество мест источник не указывает"
        }
        let parts = pricedFares
            .filter { ($0.seats ?? 0) > 0 }
            .map { "\($0.name.isEmpty ? "Место" : $0.name): \($0.seats ?? 0)" }
        return parts.joined(separator: " · ")
    }

    var dayKey: String { BelarusTime.dayKey(departure) }
}

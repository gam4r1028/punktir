import Foundation

enum TransferHub: String, Codable, CaseIterable, Identifiable, Hashable {
    case any
    case zhlobin
    case kalinkovichi
    case directOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .any: return "Любая пересадка"
        case .zhlobin: return "Через Жлобин"
        case .kalinkovichi: return "Через Калинковичи"
        case .directOnly: return "Только прямые"
        }
    }
}

enum TransferRisk: String, Codable, Hashable {
    case comfortable
    case tight
    case impossible

    var title: String {
        switch self {
        case .comfortable: return "Комфортная пересадка"
        case .tight: return "Короткая пересадка"
        case .impossible: return "Невозможная пересадка"
        }
    }
}

enum RouteSort: String, Codable, CaseIterable, Identifiable, Hashable {
    case recommended
    case fastest
    case cheapest
    case maxCityTime
    case earlyHome
    case minTransfers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recommended: return "Рекомендуемые"
        case .fastest: return "Самый быстрый"
        case .cheapest: return "Самый дешёвый"
        case .maxCityTime: return "Максимум времени в Гомеле"
        case .earlyHome: return "Пораньше домой"
        case .minTransfers: return "Минимум пересадок"
        }
    }
}

/// Комбинация «туда и обратно», собранная только из доступных для продажи сегментов.
struct RouteOption: Codable, Identifiable, Hashable {
    var id: String
    var outbound: [TrainSegment]
    var inbound: [TrainSegment]
    var originStationID: String
    var destinationStationID: String
    var note: String?
    var previousPrice: Double?

    var allSegments: [TrainSegment] { outbound + inbound }

    var outboundDeparture: Date { outbound.first?.departure ?? .distantFuture }
    var outboundArrival: Date { outbound.last?.arrival ?? .distantFuture }
    var returnDeparture: Date { inbound.first?.departure ?? .distantFuture }
    var returnArrival: Date { inbound.last?.arrival ?? .distantFuture }

    /// Чистое время в городе назначения (от прибытия туда до отправления обратно).
    var cityStayMinutes: Int {
        max(0, Int(returnDeparture.timeIntervalSince(outboundArrival) / 60))
    }

    var outboundTravelMinutes: Int {
        max(0, Int(outboundArrival.timeIntervalSince(outboundDeparture) / 60))
    }

    var returnTravelMinutes: Int {
        max(0, Int(returnArrival.timeIntervalSince(returnDeparture) / 60))
    }

    var totalTravelMinutes: Int { outboundTravelMinutes + returnTravelMinutes }

    /// Если хотя бы у одного сегмента цена неизвестна, итог тоже неизвестен.
    var pricedTotal: Double? {
        let prices = allSegments.compactMap(\.minPrice)
        guard prices.count == allSegments.count, !allSegments.isEmpty else { return nil }
        return prices.reduce(0, +)
    }

    var totalPrice: Double { pricedTotal ?? 0 }

    var transferCount: Int {
        max(0, outbound.count - 1) + max(0, inbound.count - 1)
    }

    var outboundTransferStationID: String? {
        outbound.count > 1 ? outbound[0].toStationID : nil
    }

    var inboundTransferStationID: String? {
        inbound.count > 1 ? inbound[0].toStationID : nil
    }

    var transferStationIDs: [String] {
        [outboundTransferStationID, inboundTransferStationID].compactMap { $0 }
    }

    var outboundTransferMinutes: Int? {
        guard outbound.count > 1 else { return nil }
        return Self.minutes(from: outbound[0].arrival, to: outbound[1].departure)
    }

    var inboundTransferMinutes: Int? {
        guard inbound.count > 1 else { return nil }
        return Self.minutes(from: inbound[0].arrival, to: inbound[1].departure)
    }

    var minimumLayoverMinutes: Int? {
        [outboundTransferMinutes, inboundTransferMinutes].compactMap { $0 }.min()
    }

    func transferRisk(minimumMinutes: Int) -> TransferRisk {
        guard let minimum = minimumLayoverMinutes else { return .comfortable }
        if minimum < minimumMinutes { return .tight }
        if minimum < max(minimumMinutes, 20) { return .tight }
        return .comfortable
    }

    var hasConfirmedSeatsForAllSegments: Bool { allSegments.allSatisfy(\.hasConfirmedSeats) }

    /// Худший статус среди использованных сегментов: live только если все сегменты live.
    var dataStatus: DataStatus {
        let statuses = allSegments.map(\.dataStatus)
        if statuses.allSatisfy({ $0 == .live }) { return .live }
        if statuses.allSatisfy({ $0 == .manual }) { return .manual }
        if statuses.contains(.error) { return .error }
        if statuses.contains(.unavailable) { return .unavailable }
        return .cached
    }

    var fetchedAt: Date? {
        allSegments.compactMap(\.fetchedAt).min()
    }

    var dataMethods: [DataOriginMethod] {
        Array(Set(allSegments.map(\.dataMethod)))
    }

    static func minutes(from start: Date, to end: Date) -> Int {
        Int((end.timeIntervalSince(start) / 60).rounded())
    }
}

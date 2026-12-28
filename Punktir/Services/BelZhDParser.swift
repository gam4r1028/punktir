import Foundation

enum BelZhDError: LocalizedError {
    case invalidURL
    case noStationsConfigured
    case offline(String)
    case verificationRequired
    case sourceReturnedNoPage
    case allPairsFailed([String])

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Не удалось собрать адрес страницы pass.rw.by."
        case .noStationsConfigured: return "У выбранных станций не заполнены коды для поиска на pass.rw.by."
        case .offline(let detail): return "Нет связи с pass.rw.by: \(detail)"
        case .verificationRequired: return "Сайт показал проверку браузера вместо расписания. Повторите позже или импортируйте снимок вручную."
        case .sourceReturnedNoPage: return "Источник не вернул страницу расписания."
        case .allPairsFailed(let details): return "Не удалось загрузить расписание: \(details.joined(separator: "; "))"
        }
    }
}

struct RouteFetchRequest: Hashable {
    let id: String
    let fromStationID: String
    let toStationID: String
    let dayKey: String
    let fromName: String
    let toName: String
    let fromExpressCode: String
    let toExpressCode: String
    let url: URL
}

struct RawParsedFare: Codable, Hashable {
    var name: String?
    var price: Double?
    var seats: Int?
    var seatsKnown: Bool?
    var currency: String?
}

struct RawParsedRow: Codable, Hashable {
    var number: String
    var trainType: String
    var title: String
    var dep: String
    var arr: String
    var from: String
    var to: String
    var durationMin: Int
    var days: String
    var fares: [RawParsedFare]
    var ticketSalesAllowed: Bool
}

struct RawParsedPage: Codable, Hashable {
    var id: String
    var status: Int?
    var rows: [RawParsedRow]
    var notFound: Bool?
    var challenge: Bool?
    var message: String?
}

/// Чистое преобразование JSON, извлечённого из DOM официальной страницы, в модели
/// приложения. Не зависит от WebKit и покрывается unit-тестами.
enum BelZhDParser {
    static func parseTimeMinutes(_ raw: String) -> Int? {
        let pattern = #"(?<!\d)(\d{1,2}):(\d{2})(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let hourRange = Range(match.range(at: 1), in: raw),
              let minuteRange = Range(match.range(at: 2), in: raw),
              let hour = Int(raw[hourRange]), let minute = Int(raw[minuteRange]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    static func segments(
        from page: RawParsedPage,
        request: RouteFetchRequest,
        fetchedAt: Date = Date(),
        status: DataStatus = .live,
        method: DataOriginMethod = .web
    ) throws -> [TrainSegment] {
        if page.challenge == true {
            throw BelZhDError.verificationRequired
        }
        if let message = page.message, !message.isEmpty {
            throw BelZhDError.offline(message)
        }
        if let status = page.status, !(200..<300).contains(status) {
            throw BelZhDError.offline("HTTP \(status)")
        }
        guard let dayStart = BelarusTime.date(fromDayKey: request.dayKey) else {
            throw BelZhDError.invalidURL
        }

        var result: [TrainSegment] = []
        for row in page.rows {
            guard let depMinutes = parseTimeMinutes(row.dep) else { continue }
            let departure = dayStart.addingTimeInterval(TimeInterval(depMinutes * 60))
            let durationMinutes: Int
            if row.durationMin > 0 {
                durationMinutes = row.durationMin
            } else if let arrMinutes = parseTimeMinutes(row.arr) {
                durationMinutes = arrMinutes >= depMinutes ? arrMinutes - depMinutes : arrMinutes + 24 * 60 - depMinutes
            } else {
                continue
            }
            guard durationMinutes > 0 else { continue }
            let arrival = departure.addingTimeInterval(TimeInterval(durationMinutes * 60))

            var fares: [FareOption] = []
            var lastClassName = ""
            for raw in row.fares {
                let trimmedName = (raw.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedName.isEmpty { lastClassName = trimmedName }
                guard let price = raw.price, price >= 0 else { continue }
                let known = raw.seatsKnown ?? false
                let seats = known ? max(0, raw.seats ?? 0) : nil
                fares.append(FareOption(
                    name: trimmedName.isEmpty ? (lastClassName.isEmpty ? "Полный" : lastClassName) : trimmedName,
                    price: price,
                    seats: seats,
                    seatsKnown: known,
                    currency: (raw.currency?.isEmpty == false ? raw.currency! : "BYN")
                ))
            }

            let number = row.number.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !number.isEmpty else { continue }
            let safeID = "\(request.dayKey)-\(number)-\(request.fromStationID)-\(request.toStationID)"
                .replacingOccurrences(of: " ", with: "_")
            result.append(TrainSegment(
                id: safeID,
                trainNumber: number,
                title: row.title.trimmingCharacters(in: .whitespacesAndNewlines),
                fromStationID: request.fromStationID,
                toStationID: request.toStationID,
                trainType: TrainType.from(siteCode: row.trainType),
                departure: departure,
                arrival: arrival,
                durationMinutes: durationMinutes,
                fares: fares,
                ticketSalesAllowed: row.ticketSalesAllowed && !fares.isEmpty,
                daysDescription: row.days.trimmingCharacters(in: .whitespacesAndNewlines),
                dataStatus: status,
                dataMethod: method,
                fetchedAt: fetchedAt,
                sourceURL: request.url.absoluteString
            ))
        }
        return result
    }

    static func decodePages(_ jsonString: String) throws -> [RawParsedPage] {
        guard let data = jsonString.data(using: .utf8) else {
            throw BelZhDError.sourceReturnedNoPage
        }
        return try JSONDecoder().decode([RawParsedPage].self, from: data)
    }
}

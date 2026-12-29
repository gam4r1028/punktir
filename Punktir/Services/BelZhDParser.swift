import Foundation

enum BelZhDError: LocalizedError {
    case invalidURL
    case noStationsConfigured
    case offline(String)
    case verificationRequired
    case sourceReturnedNoPage
    case unrecognizedPage
    case allPairsFailed([String])

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Не удалось собрать адрес страницы pass.rw.by."
        case .noStationsConfigured: return "У выбранных станций не заполнены коды для поиска на pass.rw.by."
        case .offline(let detail): return "Нет связи с pass.rw.by: \(detail)"
        case .verificationRequired: return "Сайт показал проверку браузера вместо расписания. Повторите позже или импортируйте снимок вручную."
        case .sourceReturnedNoPage: return "Источник не вернул страницу расписания."
        case .unrecognizedPage: return "Не удалось прочитать расписание. Откройте страницу БЖД и повторите загрузку."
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
    var fromESRCode: String? = nil
    var toESRCode: String? = nil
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
    static func normalizedText(_ raw: String?) -> String {
        guard let raw else { return "" }
        return raw
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{2009}", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    static func normalizeTrainNumber(_ raw: String?) -> String {
        normalizedText(raw).replacingOccurrences(of: " ", with: "").uppercased()
    }

    static func normalizeCurrency(_ raw: String?) -> String {
        let value = normalizedText(raw).uppercased()
        if value.isEmpty { return "BYN" }
        if value.contains("BYN") { return "BYN" }
        let letters = value.filter { $0.isLetter }
        if letters.count >= 3 { return String(letters.prefix(3)) }
        return value
    }

    static func normalizeDaysDescription(_ raw: String?) -> String {
        var value = normalizedText(raw)
        let pattern = #"^(?:(?:дни|режим)\s+курсирования|days\s+of\s+operation)\s*:\s*"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            let range = NSRange(value.startIndex..., in: value)
            value = regex.stringByReplacingMatches(in: value, range: range, withTemplate: "")
        }
        return normalizedText(value)
    }

    static func parseTimeMinutes(_ raw: String) -> Int? {
        let normalized = normalizedText(raw)
        let pattern = #"(?<!\d)(\d{1,2}):(\d{2})(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)),
              let hourRange = Range(match.range(at: 1), in: normalized),
              let minuteRange = Range(match.range(at: 2), in: normalized),
              let hour = Int(normalized[hourRange]), let minute = Int(normalized[minuteRange]),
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
            if let arrMinutes = parseTimeMinutes(row.arr) {
                let clockDuration = (arrMinutes - depMinutes + 24 * 60) % (24 * 60)
                guard durationMinutes % (24 * 60) == clockDuration else {
                    throw BelZhDError.unrecognizedPage
                }
            }
            let arrival = departure.addingTimeInterval(TimeInterval(durationMinutes * 60))

            var fares: [FareOption] = []
            var lastClassName = ""
            for raw in row.fares {
                let trimmedName = normalizedText(raw.name)
                if !trimmedName.isEmpty { lastClassName = trimmedName }
                guard let price = raw.price, price.isFinite, price >= 0 else { continue }
                let name = trimmedName.isEmpty ? (lastClassName.isEmpty ? "Полный" : lastClassName) : trimmedName
                let known = raw.seatsKnown == true && raw.seats != nil && (raw.seats ?? -1) >= 0
                let seats: Int? = known ? raw.seats : nil
                let currency = normalizeCurrency(raw.currency)

                // Один и тот же класс с той же ценой сайт отдаёт несколькими
                // строками (например, основная и дополнительная группа мест).
                // Складываем подтверждённые места, а не показываем дубли тарифа.
                if let index = fares.firstIndex(where: {
                    $0.name.caseInsensitiveCompare(name) == .orderedSame
                        && $0.currency.caseInsensitiveCompare(currency) == .orderedSame
                        && abs(($0.price ?? -1) - price) < 0.005
                }) {
                    let existing = fares[index]
                    let combinedKnown = existing.seatsKnown || known
                    let combinedSeats: Int? = combinedKnown
                        ? (existing.seats ?? 0) + (seats ?? 0)
                        : nil
                    fares[index] = FareOption(
                        name: existing.name,
                        price: existing.price,
                        seats: combinedSeats,
                        seatsKnown: combinedKnown,
                        currency: existing.currency
                    )
                } else {
                    fares.append(FareOption(
                        name: name,
                        price: price,
                        seats: seats,
                        seatsKnown: known,
                        currency: currency
                    ))
                }
            }

            let number = normalizeTrainNumber(row.number)
            guard !number.isEmpty else { continue }
            let safeID = "\(request.dayKey)-\(number)-\(request.fromStationID)-\(request.toStationID)"
                .replacingOccurrences(of: " ", with: "_")
            result.append(TrainSegment(
                id: safeID,
                trainNumber: number,
                title: normalizedText(row.title),
                fromStationID: request.fromStationID,
                toStationID: request.toStationID,
                trainType: TrainType.from(siteCode: normalizedText(row.trainType)),
                departure: departure,
                arrival: arrival,
                durationMinutes: durationMinutes,
                fares: fares,
                ticketSalesAllowed: row.ticketSalesAllowed && !fares.isEmpty,
                daysDescription: normalizeDaysDescription(row.days),
                dataStatus: status,
                dataMethod: method,
                fetchedAt: fetchedAt,
                sourceURL: request.url.absoluteString
            ))
        }
        if result.count != page.rows.count || (result.isEmpty && page.notFound != true) {
            throw BelZhDError.unrecognizedPage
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

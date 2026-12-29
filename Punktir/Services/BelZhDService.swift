import Foundation

struct BelZhDFetchResult {
    var segments: [TrainSegment]
    var attemptedPairs: Int
    var succeededPairs: Int
    var failedPairs: Int
    var successfulPairKeys: Set<SchedulePairKey>
    var attemptedPairKeys: Set<SchedulePairKey>
    var errors: [String]
    var fetchedAt: Date
    var anyChallenge: Bool
}

/// Формирует запросы к официальному сайту и превращает DOM-страницы в сегменты.
/// Сеть и WebKit изолированы за протоколом `ScheduleWebLoading`, поэтому сервис
/// можно тестировать с подставным загрузчиком.
@MainActor
final class BelZhDService {
    private let loader: ScheduleWebLoading

    init(loader: ScheduleWebLoading) {
        self.loader = loader
    }

    convenience init() {
        self.init(loader: WebKitScheduleLoader())
    }

    static func routeURL(from: Station, to: Station, dayKey: String) -> URL? {
        var components = URLComponents(string: "https://pass.rw.by/ru/route/")
        components?.queryItems = [
            URLQueryItem(name: "from", value: from.name),
            URLQueryItem(name: "from_exp", value: from.expressCode),
            URLQueryItem(name: "from_esr", value: from.esrCode ?? ""),
            URLQueryItem(name: "to", value: to.name),
            URLQueryItem(name: "to_exp", value: to.expressCode),
            URLQueryItem(name: "to_esr", value: to.esrCode ?? ""),
            URLQueryItem(name: "date", value: dayKey)
        ]
        return components?.url
    }

    /// Прямой запрос и запросы через каждый узел пересадок для каждого дня.
    static func makeRequests(
        origin: Station,
        destination: Station,
        outboundDate: Date,
        returnDate: Date,
        hubs: [Station]
    ) -> [RouteFetchRequest] {
        guard origin.hasScheduleCode, destination.hasScheduleCode, origin.id != destination.id else {
            return []
        }
        let dayKeys = Array(Set([BelarusTime.dayKey(outboundDate), BelarusTime.dayKey(returnDate)])).sorted()
        var requests: [RouteFetchRequest] = []
        var seen = Set<String>()

        func append(from: Station, to: Station, dayKey: String) {
            guard from.id != to.id, from.hasScheduleCode, to.hasScheduleCode else { return }
            let id = "\(dayKey)-\(from.id)-\(to.id)"
            guard !seen.contains(id), let url = routeURL(from: from, to: to, dayKey: dayKey) else { return }
            seen.insert(id)
            requests.append(RouteFetchRequest(
                id: id,
                fromStationID: from.id,
                toStationID: to.id,
                dayKey: dayKey,
                fromName: from.shortName,
                toName: to.shortName,
                fromExpressCode: from.expressCode,
                toExpressCode: to.expressCode,
                url: url,
                fromESRCode: from.esrCode,
                toESRCode: to.esrCode
            ))
        }

        let usableHubs = hubs.filter { $0.id != origin.id && $0.id != destination.id && $0.hasScheduleCode }
        for dayKey in dayKeys {
            append(from: origin, to: destination, dayKey: dayKey)
            for hub in usableHubs {
                append(from: origin, to: hub, dayKey: dayKey)
                append(from: hub, to: destination, dayKey: dayKey)
            }
            append(from: destination, to: origin, dayKey: dayKey)
            for hub in usableHubs {
                append(from: destination, to: hub, dayKey: dayKey)
                append(from: hub, to: origin, dayKey: dayKey)
            }
        }
        return requests
    }

    func clearWebsiteData() async {
        await loader.clearWebsiteData()
    }

    func fetchSchedule(
        origin: Station,
        destination: Station,
        outboundDate: Date,
        returnDate: Date,
        hubs: [Station],
        fetchedAt: Date = Date()
    ) async throws -> BelZhDFetchResult {
        let requests = Self.makeRequests(
            origin: origin,
            destination: destination,
            outboundDate: outboundDate,
            returnDate: returnDate,
            hubs: hubs
        )
        guard !requests.isEmpty else { throw BelZhDError.noStationsConfigured }

        let pages = try await loader.fetchRoutePages(requests)
        let requestByID = Dictionary(uniqueKeysWithValues: requests.map { ($0.id, $0) })
        var segments: [TrainSegment] = []
        var successfulKeys = Set<SchedulePairKey>()
        var errors: [String] = []
        var succeeded = 0
        var anyChallenge = false

        for page in pages {
            guard let request = requestByID[page.id] else { continue }
            let label = "\(request.fromName) → \(request.toName), \(request.dayKey)"
            if page.challenge == true {
                anyChallenge = true
                errors.append("\(label): сайт показал проверку браузера")
                continue
            }
            if let message = page.message, !message.isEmpty {
                errors.append("\(label): \(message)")
                continue
            }
            do {
                let parsed = try BelZhDParser.segments(from: page, request: request, fetchedAt: fetchedAt, status: .live, method: .web)
                segments.append(contentsOf: parsed)
                successfulKeys.insert(SchedulePairKey(fromStationID: request.fromStationID, toStationID: request.toStationID, dayKey: request.dayKey))
                succeeded += 1
            } catch {
                errors.append("\(label): \(error.localizedDescription)")
            }
        }

        // Страницы, которые не вернулись вовсе, тоже считаем неуспешными.
        let processed = Set(pages.map(\.id))
        for request in requests where !processed.contains(request.id) {
            errors.append("\(request.fromName) → \(request.toName), \(request.dayKey): страница не загружена")
        }

        if succeeded == 0 {
            if anyChallenge { throw BelZhDError.verificationRequired }
            throw BelZhDError.allPairsFailed(errors)
        }

        let attemptedKeys = Set(requests.map {
            SchedulePairKey(fromStationID: $0.fromStationID, toStationID: $0.toStationID, dayKey: $0.dayKey)
        })
        return BelZhDFetchResult(
            segments: segments,
            attemptedPairs: requests.count,
            succeededPairs: succeeded,
            failedPairs: requests.count - succeeded,
            successfulPairKeys: successfulKeys,
            attemptedPairKeys: attemptedKeys,
            errors: errors,
            fetchedAt: fetchedAt,
            anyChallenge: anyChallenge
        )
    }
}

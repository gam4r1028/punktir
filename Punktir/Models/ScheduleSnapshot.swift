import Foundation

/// Ключ, по которому живой запрос заменяет сегменты сохранённого расписания.
struct SchedulePairKey: Codable, Hashable {
    var fromStationID: String
    var toStationID: String
    var dayKey: String
}

struct PriceChange: Codable, Hashable, Identifiable {
    var id: String { "\(segmentID)|\(oldPrice ?? -1)|\(newPrice ?? -1)" }
    var segmentID: String
    var trainNumber: String
    var routeDescription: String
    var oldPrice: Double?
    var newPrice: Double?
}

struct ScheduleUpdateRecord: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var date: Date
    var status: DataStatus
    var method: DataOriginMethod
    var attemptedPairs: Int
    var succeededPairs: Int
    var failedPairs: Int
    var priceChanges: [PriceChange]
    var scheduleChangedSegments: Int
    var message: String
}

/// Снимок расписания. Может быть встроенным ручным снимком, живым результатом
/// разбора pass.rw.by, импортированным файлом или кэшем прошлых загрузок.
struct ScheduleSnapshot: Codable, Hashable {
    var schemaVersion: Int
    var source: String
    var sourceURL: String
    var status: DataStatus
    var method: DataOriginMethod
    var fetchedAt: Date
    var note: String
    var segments: [TrainSegment]
    var parserRevision: Int? = nil

    init(
        schemaVersion: Int = 1,
        source: String = "Белорусская железная дорога",
        sourceURL: String = "https://pass.rw.by/",
        status: DataStatus = .manual,
        method: DataOriginMethod = .bundled,
        fetchedAt: Date = Date(),
        note: String = "",
        segments: [TrainSegment] = [],
        parserRevision: Int? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.source = source
        self.sourceURL = sourceURL
        self.status = status
        self.method = method
        self.fetchedAt = fetchedAt
        self.note = note
        self.segments = segments
        self.parserRevision = parserRevision
    }

    var pairs: Set<SchedulePairKey> {
        Set(segments.map { SchedulePairKey(fromStationID: $0.fromStationID, toStationID: $0.toStationID, dayKey: $0.dayKey) })
    }

    var coveredDays: [String] {
        Array(Set(segments.map(\.dayKey))).sorted()
    }
}

struct PersistedState: Codable {
    var schemaVersion: Int = 1
    var trips: [Trip] = []
    var activeTripID: UUID?
    var settings: AppSettings = AppSettings()
    var schedule: ScheduleSnapshot?
    var customStations: [Station] = []
    var updateHistory: [ScheduleUpdateRecord] = []
    var onboardingCompleted: Bool = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case schemaVersion, trips, activeTripID, settings, schedule, customStations, updateHistory, onboardingCompleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        trips = try c.decodeIfPresent([Trip].self, forKey: .trips) ?? []
        activeTripID = try c.decodeIfPresent(UUID.self, forKey: .activeTripID)
        settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
        schedule = try c.decodeIfPresent(ScheduleSnapshot.self, forKey: .schedule)
        customStations = try c.decodeIfPresent([Station].self, forKey: .customStations) ?? []
        updateHistory = try c.decodeIfPresent([ScheduleUpdateRecord].self, forKey: .updateHistory) ?? []
        onboardingCompleted = try c.decodeIfPresent(Bool.self, forKey: .onboardingCompleted) ?? false
    }
}

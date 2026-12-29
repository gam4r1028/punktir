import Foundation

struct ScheduleMergeOutcome {
    var snapshot: ScheduleSnapshot
    var record: ScheduleUpdateRecord
    var bannerText: String
}

/// Чистое слияние свежих страниц с прежним снимком. Успешно загруженные пары
/// полностью заменяются (включая честное «поездов нет»), а неудавшиеся пары
/// сохраняют прежние данные, но помечаются как кэш, а не как live.
enum ScheduleMerger {
    static func merge(
        previous: ScheduleSnapshot,
        result: BelZhDFetchResult,
        now: Date = Date()
    ) -> ScheduleMergeOutcome {
        let succeededKeys = result.successfulPairKeys
        var kept: [TrainSegment] = []

        for var segment in previous.segments {
            let key = SchedulePairKey(
                fromStationID: segment.fromStationID,
                toStationID: segment.toStationID,
                dayKey: segment.dayKey
            )
            if succeededKeys.contains(key) {
                // Пара успешно перезагружена: старые сегменты заменяются свежими.
                continue
            }
            if result.attemptedPairKeys.contains(key) {
                // Запрос по этой паре не удался — прежние данные больше не live.
                if segment.dataStatus == .live { segment.dataStatus = .cached }
            }
            kept.append(segment)
        }

        let merged = (kept + result.segments).sorted { lhs, rhs in
            if lhs.departure != rhs.departure { return lhs.departure < rhs.departure }
            if lhs.trainNumber != rhs.trainNumber { return lhs.trainNumber < rhs.trainNumber }
            return lhs.id < rhs.id
        }

        let allSucceeded = result.failedPairs == 0 && result.errors.isEmpty
        let status: DataStatus
        if merged.isEmpty {
            status = .unavailable
        } else if allSucceeded, merged.allSatisfy({ $0.dataStatus == .live }) {
            status = .live
        } else if merged.allSatisfy({ $0.dataStatus == .manual }) {
            status = .manual
        } else {
            status = .cached
        }

        let diff = RouteSearchService.diff(old: previous.segments, new: merged)
        var noteParts: [String] = []
        noteParts.append("Загружено страниц: \(result.succeededPairs) из \(result.attemptedPairs).")
        if result.failedPairs > 0 {
            noteParts.append("Не удалось загрузить: \(result.failedPairs). Данные по этим парам оставлены из кэша.")
        }
        if !diff.priceChanges.isEmpty {
            noteParts.append("Цены изменились в \(diff.priceChanges.count) сегментах.")
        }
        if diff.scheduleChanges > 0 {
            noteParts.append("Время отправления или прибытия изменилось в \(diff.scheduleChanges) сегментах.")
        }
        if !result.errors.isEmpty {
            noteParts.append(result.errors.prefix(3).joined(separator: "; "))
        }
        let note = noteParts.joined(separator: " ")

        let snapshot = ScheduleSnapshot(
            schemaVersion: previous.schemaVersion,
            source: "Белорусская железная дорога",
            sourceURL: "https://pass.rw.by/",
            status: status,
            method: .web,
            fetchedAt: result.fetchedAt,
            note: note,
            segments: merged,
            parserRevision: ScheduleDataPolicy.parserRevision
        )

        let banner: String
        if allSucceeded {
            let base = "Расписание обновлено: \(result.succeededPairs) из \(result.attemptedPairs) страниц."
            banner = diff.priceChanges.isEmpty ? base : base + " Изменились цены: \(diff.priceChanges.count)."
        } else {
            banner = "Частичное обновление: \(result.succeededPairs) из \(result.attemptedPairs) страниц. Неудачные данные помечены как кэш."
        }

        let record = ScheduleUpdateRecord(
            date: now,
            status: status,
            method: .web,
            attemptedPairs: result.attemptedPairs,
            succeededPairs: result.succeededPairs,
            failedPairs: result.failedPairs,
            priceChanges: diff.priceChanges,
            scheduleChangedSegments: diff.scheduleChanges,
            message: note
        )
        return ScheduleMergeOutcome(snapshot: snapshot, record: record, bannerText: banner)
    }
}

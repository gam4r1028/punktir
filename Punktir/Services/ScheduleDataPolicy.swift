import Foundation

/// Старые встроенные таблицы не являются доказательством существования поезда.
/// В обычную выдачу попадают только загрузки текущего парсера и их сохранённый кэш.
enum ScheduleDataPolicy {
    static let parserRevision = 2

    static var empty: ScheduleSnapshot {
        ScheduleSnapshot(status: .unavailable, method: .web,
                         fetchedAt: Date(timeIntervalSince1970: 0),
                         note: "Расписание ещё не загружено. Нажмите «Найти поезда».")
    }

    static func restore(_ saved: ScheduleSnapshot?) -> ScheduleSnapshot? {
        guard var snapshot = saved, snapshot.parserRevision == parserRevision else { return nil }
        snapshot.segments = snapshot.segments.filter { $0.dataMethod == .web }.map { segment in
            var copy = segment
            if copy.dataStatus == .live { copy.dataStatus = .cached }
            return copy
        }
        snapshot.status = snapshot.segments.isEmpty ? .unavailable : .cached
        snapshot.note = "Сохранённое расписание. Обновите его перед поездкой."
        return snapshot
    }
}

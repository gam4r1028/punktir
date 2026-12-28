import Foundation

/// Статус происхождения данных. Кэш и ручной снимок никогда не маскируются под live.
enum DataStatus: String, Codable, CaseIterable, Hashable {
    case live
    case cached
    case manual
    case unavailable
    case error

    var title: String {
        switch self {
        case .live: return "Актуально"
        case .cached: return "Кэш"
        case .manual: return "Ручной снимок"
        case .unavailable: return "Недоступно"
        case .error: return "Ошибка"
        }
    }

    var icon: String {
        switch self {
        case .live: return "dot.radiowaves.left.and.right"
        case .cached: return "clock.arrow.circlepath"
        case .manual: return "square.and.arrow.down"
        case .unavailable: return "wifi.slash"
        case .error: return "exclamationmark.triangle"
        }
    }

    var detail: String {
        switch self {
        case .live: return "Получено с pass.rw.by только что"
        case .cached: return "Сохранённые данные; могут быть неактуальны"
        case .manual: return "Снимок с pass.rw.by; перед покупкой проверьте сайт"
        case .unavailable: return "Источник не вернул расписание"
        case .error: return "Не удалось обновить данные"
        }
    }

    /// Чем больше значение, тем «свежее» происхождение данных.
    var freshnessRank: Int {
        switch self {
        case .live: return 4
        case .cached: return 3
        case .manual: return 2
        case .unavailable: return 1
        case .error: return 0
        }
    }
}

enum DataOriginMethod: String, Codable, Hashable {
    case bundled
    case web
    case imported
    case manualEditor

    var title: String {
        switch self {
        case .bundled: return "Встроенный снимок"
        case .web: return "pass.rw.by"
        case .imported: return "Импорт"
        case .manualEditor: return "Ручной ввод"
        }
    }
}

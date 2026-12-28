import Foundation
import ActivityKit

/// Визуальный стиль минималистичной Live Activity: этап определяет, что
/// показывать крупно — подготовку, обратный отсчёт, линию пути или пересадку.
enum TripActivityStyle: String, Codable, Hashable {
    case idle
    case preparation
    case departureSoon
    case stationWarning
    case transit
    case transfer
    case city
    case completed
}

/// Цветовая роль этапа. Серый — подготовка, синий — путь, фиолетовый —
/// пересадка, оранжевый — предупреждение, зелёный — прибытие/город.
enum TripActivityTone: String, Codable, Hashable {
    case neutral
    case accent
    case violet
    case warning
    case positive
}

/// Атрибуты Live Activity. Файл компилируется и в основном приложении, и в
/// расширении Widget Extension, поэтому зависит только от Foundation и ActivityKit.
struct TripActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        // Поля совместимости с основным приложением (этап, событие, прогресс).
        var phaseRaw: String
        var phaseTitle: String
        var phaseSymbol: String
        var routeSummary: String
        var statusLine: String
        var nextStopName: String
        var nextStopTime: Date?
        var countdownTitle: String
        var countdownDate: Date?
        var legLabel: String
        var progress: Double
        var isLiveData: Bool
        var gpsStateText: String
        var updatedAt: Date
        var returnDate: Date?

        // Минималистичная фазовая подача для экрана блокировки и Dynamic Island.
        var styleRaw: String = TripActivityStyle.idle.rawValue
        var toneRaw: String = TripActivityTone.neutral.rawValue
        var headline: String = ""
        var detailLine: String = ""
        /// Главное время стиля: время отправления в подготовке, дедлайн
        /// обратного отсчёта в пересадке/городе, время прибытия в пути.
        var timerDate: Date?
        var lineStartName: String = ""
        var lineEndName: String = ""
        var lineStartDate: Date?
        var lineEndDate: Date?
        var lineProgress: Double = 0
        /// За 20 минут до отправления/посадки — предупреждение «пора на вокзал».
        var isStationWarning: Bool = false

        var style: TripActivityStyle {
            TripActivityStyle(rawValue: styleRaw) ?? .idle
        }

        var tone: TripActivityTone {
            TripActivityTone(rawValue: toneRaw) ?? .neutral
        }
    }

    var tripID: String
    var tripTitle: String
    var originName: String
    var destinationName: String
    var outboundDate: Date
    var returnDate: Date
}

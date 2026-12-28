import Foundation

/// Вся железнодорожная сеть Беларуси живёт в одном часовом поясе (UTC+3, без перехода
/// на летнее время), поэтому расписания и таймеры интерпретируются в Europe/Minsk
/// независимо от часового пояса устройства.
enum BelarusTime {
    static let timeZone = TimeZone(identifier: "Europe/Minsk") ?? TimeZone(secondsFromGMT: 3 * 3600)!
    static let locale = Locale(identifier: "ru_RU")

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        calendar.firstWeekday = 2
        return calendar
    }

    static func date(day: Date, hour: Int, minute: Int, second: Int = 0) -> Date {
        let calendar = calendar
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = hour
        components.minute = minute
        components.second = second
        return calendar.date(from: components) ?? day
    }

    static func date(fromDayKey key: String, hour: Int = 0, minute: Int = 0) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components)
    }

    static func dayKey(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    static func addingDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func hours(_ date: Date) -> Int {
        calendar.component(.hour, from: date)
    }

    static func minutesOfDay(_ date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func sameDay(_ lhs: Date, _ rhs: Date) -> Bool {
        calendar.isDate(lhs, inSameDayAs: rhs)
    }

    /// «Сегодня», «Завтра», «29 декабря» — для заголовков и карточек.
    static func humanDay(_ date: Date, relativeTo now: Date = Date()) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Сегодня" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) { return "Завтра" }
        return DateFormatters.dayLong.string(from: date)
    }
}

enum DateFormatters {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = BelarusTime.locale
        f.timeZone = BelarusTime.timeZone
        f.dateFormat = format
        return f
    }

    static let time = formatter("HH:mm")
    static let dayLong = formatter("d MMMM, EEEE")
    static let dayShort = formatter("d MMMM")
    static let dayWithWeekday = formatter("d MMM, EEE")
    static let dateTime = formatter("d MMM, HH:mm")
    static let full = formatter("d MMMM yyyy, HH:mm")
    static let weekday = formatter("EEEE")
    static let monthYear = formatter("LLLL yyyy")
    static let isoDay = formatter("yyyy-MM-dd")
    static let history = formatter("d MMM, HH:mm:ss")
}

enum DurationFormat {
    /// «4 ч 41 мин», «27 мин», «2 д 3 ч».
    static func short(minutes: Int) -> String {
        let total = max(0, minutes)
        let days = total / (24 * 60)
        let hours = (total % (24 * 60)) / 60
        let mins = total % 60
        if days > 0 { return hours > 0 ? "\(days) д \(hours) ч" : "\(days) д" }
        if hours > 0 { return mins > 0 ? "\(hours) ч \(mins) мин" : "\(hours) ч" }
        return "\(mins) мин"
    }

    /// «02:45:18» — фиксированная ширина для таймеров.
    static func clock(seconds: TimeInterval) -> String {
        let value = max(0, Int(seconds.rounded(.down)))
        let hours = value / 3600
        let mins = (value % 3600) / 60
        let secs = value % 60
        if hours >= 100 { return String(format: "%03d:%02d:%02d", hours, mins, secs) }
        return String(format: "%02d:%02d:%02d", hours, mins, secs)
    }

    static func clock(minutes: Int) -> String {
        clock(seconds: TimeInterval(max(0, minutes) * 60))
    }
}

enum Money {
    private static let decimalFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = BelarusTime.locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        f.usesGroupingSeparator = true
        f.groupingSeparator = "\u{00A0}"
        f.decimalSeparator = ","
        return f
    }()

    static func number(_ value: Double) -> String {
        decimalFormatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    static func format(_ value: Double, currency: Bool = true) -> String {
        let base = number(value)
        return currency ? "\(base) BYN" : base
    }

    static func signed(_ value: Double) -> String {
        if value > 0 { return "+\(format(value))" }
        if value < 0 { return "−\(format(abs(value)))" }
        return format(0)
    }
}

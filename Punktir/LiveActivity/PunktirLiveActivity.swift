import ActivityKit
import SwiftUI
import WidgetKit

/// Форматирование внутри расширения. Виджет не зависит от файлов основного
/// приложения (Theme, DateFormatters и т. п.), поэтому форматтеры и цвета
/// заданы здесь локально.
private enum WidgetFormat {
    static let timeZone = TimeZone(identifier: "Europe/Minsk") ?? TimeZone(secondsFromGMT: 3 * 3600)!
    static let locale = Locale(identifier: "ru_RU")

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }

    private static let timeFormatter = formatter("HH:mm")
    private static let dateTimeFormatter = formatter("d MMM, HH:mm")

    static func time(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    static func dateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    /// Короткий обратный отсчёт для компактного Dynamic Island.
    static func compactCountdown(until target: Date?, now: Date = Date()) -> String {
        guard let target else { return "—" }
        let seconds = target.timeIntervalSince(now)
        guard seconds > 0 else { return "0м" }
        let totalMinutes = Int(seconds / 60)
        if totalMinutes < 1 { return "<1м" }
        if totalMinutes < 60 { return "\(totalMinutes)м" }
        let hours = totalMinutes / 60
        if hours < 24 {
            let minutes = totalMinutes % 60
            return minutes == 0 ? "\(hours)ч" : "\(hours)ч\(minutes)м"
        }
        let days = hours / 24
        return "\(days)д"
    }

    static func countdownText(until target: Date?, now: Date = Date()) -> String {
        guard let target else { return "Нет ближайших событий" }
        let seconds = target.timeIntervalSince(now)
        guard seconds > 0 else { return "Время наступило" }
        let totalMinutes = max(1, Int(seconds / 60))
        if totalMinutes < 60 { return "через \(totalMinutes) мин" }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours < 24 {
            return minutes == 0 ? "через \(hours) ч" : "через \(hours) ч \(minutes) мин"
        }
        let days = hours / 24
        let restHours = hours % 24
        return restHours == 0 ? "через \(days) дн" : "через \(days) дн \(restHours) ч"
    }
}

private enum WidgetPalette {
    static let neutral = Color(white: 0.66)
    static let accent = Color(red: 0.24, green: 0.55, blue: 1.0)
    static let violet = Color(red: 0.68, green: 0.48, blue: 1.0)
    static let warning = Color(red: 1.0, green: 0.64, blue: 0.26)
    static let positive = Color(red: 0.24, green: 0.84, blue: 0.60)
}

private extension TripActivityTone {
    var widgetColor: Color {
        switch self {
        case .neutral: return WidgetPalette.neutral
        case .accent: return WidgetPalette.accent
        case .violet: return WidgetPalette.violet
        case .warning: return WidgetPalette.warning
        case .positive: return WidgetPalette.positive
        }
    }
}

private extension TripActivityAttributes.ContentState {
    var displayHeadline: String {
        headline.isEmpty ? phaseTitle : headline
    }

    var displayDetail: String {
        detailLine.isEmpty ? nextStopName : detailLine
    }

    var hasTransitLine: Bool {
        style == .transit && !lineStartName.isEmpty && !lineEndName.isEmpty
    }

    var isCountdownStyle: Bool {
        switch style {
        case .preparation, .departureSoon, .stationWarning, .transfer, .city:
            return true
        case .idle, .transit, .completed:
            return false
        }
    }

    var countdownCaption: String {
        switch style {
        case .preparation, .departureSoon, .stationWarning:
            return "до отправления"
        case .transfer:
            return "до следующего поезда"
        case .city:
            return headline == "Прибытие" ? "до выхода в город" : "до вокзала"
        case .idle, .transit, .completed:
            return ""
        }
    }
}

private func tripDeepLink(_ tripID: String) -> URL? {
    URL(string: "punktir://trip/\(tripID)")
}

/// Текст обратного отсчёта: системный таймер, если цель в будущем, иначе
/// честная подпись без отрицательного времени.
private struct WidgetCountdownText: View {
    let target: Date?
    let placeholder: String
    let font: Font
    let color: Color
    var showsHours: Bool = true

    var body: some View {
        if let target, target > Date() {
            Text(
                timerInterval: Date()...target,
                countsDown: true,
                showsHours: showsHours && target.timeIntervalSinceNow >= 3600
            )
            .font(font.monospacedDigit())
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
        } else {
            Text(placeholder)
                .font(font)
                .foregroundStyle(color.opacity(0.78))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
    }
}

/// Линия пути для этапа «В пути»: станции, время и точка текущей позиции.
private struct WidgetTransitLine: View {
    let startName: String
    let endName: String
    let startDate: Date?
    let endDate: Date?
    let progress: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                let usable = max(0, proxy.size.width - 10)
                let clamped = min(1, max(0, progress))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(tint.opacity(0.25))
                        .frame(height: 4)
                    Capsule()
                        .fill(tint)
                        .frame(width: max(4, usable * clamped), height: 4)
                    Circle()
                        .fill(tint)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.black.opacity(0.3), lineWidth: 1))
                        .offset(x: usable * clamped)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 12)

            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(startName)
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if let startDate {
                        Text(WidgetFormat.time(startDate))
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(endName)
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if let endDate {
                        Text(WidgetFormat.time(endDate))
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(tint)
                            .monospacedDigit()
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Lock screen

/// Экран блокировки: минималистичная фазовая карточка. Серый — подготовка,
/// синий — путь по линии, фиолетовый — пересадка, оранжевый — «пора на
/// вокзал», зелёный — прибытие/город. Источник расписания и устаревание
/// показываются честно.
struct PunktirLiveActivityView: View {
    let context: ActivityViewContext<TripActivityAttributes>

    private var state: TripActivityAttributes.ContentState { context.state }
    private var tint: Color { state.tone.widgetColor }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if context.isStale {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Проверьте этап поездки").font(.headline)
                    Text("Нажмите, чтобы открыть Пунктир и обновить сопровождение.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                mainContent
            }
            footer
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: state.phaseSymbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(tint.opacity(0.16), in: Circle())
            Text(context.attributes.tripTitle)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Label(
                    state.isLiveData ? "Расписание: live" : "Расписание: снимок или кэш",
                    systemImage: state.isLiveData ? "dot.radiowaves.left.and.right" : "clock.arrow.circlepath"
                )
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(state.isLiveData ? WidgetPalette.positive : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("widget.dataSource")

                if context.isStale {
                    Label("Данные устарели", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(WidgetPalette.warning)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityIdentifier("widget.stale")
                }
            }
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        switch state.style {
        case .transit:
            transitContent
        case .completed, .idle:
            statusContent
        case .preparation, .departureSoon, .stationWarning, .transfer, .city:
            countdownContent
        }
    }

    private var countdownContent: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(state.displayHeadline)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(tint)
                    .lineLimit(2)
                    .minimumScaleFactor(0.78)
                if !state.displayDetail.isEmpty {
                    Text(state.displayDetail)
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(state.countdownCaption)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                WidgetCountdownText(
                    target: state.timerDate,
                    placeholder: state.timerDate == nil ? "—" : "Сейчас",
                    font: .system(.title2, design: .rounded, weight: .heavy),
                    color: tint
                )
                if let timer = state.timerDate {
                    Text("в \(WidgetFormat.time(timer))")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: 150, alignment: .trailing)
        }
    }

    private var transitContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(state.displayHeadline)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !state.displayDetail.isEmpty {
                    Text(state.displayDetail)
                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                Spacer(minLength: 4)
                if let arrival = state.lineEndDate ?? state.timerDate {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("прибытие")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        Text(WidgetFormat.time(arrival))
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                            .foregroundStyle(tint)
                            .monospacedDigit()
                    }
                }
            }
            if state.hasTransitLine {
                WidgetTransitLine(
                    startName: state.lineStartName,
                    endName: state.lineEndName,
                    startDate: state.lineStartDate,
                    endDate: state.lineEndDate,
                    progress: state.lineProgress,
                    tint: tint
                )
            } else {
                ProgressView(value: min(1, max(0, state.progress)))
                    .progressViewStyle(.linear)
                    .tint(tint)
            }
        }
    }

    private var statusContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(state.displayHeadline)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(tint)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if !state.displayDetail.isEmpty {
                Text(state.displayDetail)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Label(state.gpsStateText, systemImage: "location.fill")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text("обновлено \(WidgetFormat.time(state.updatedAt))")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}

// MARK: - Widget

struct PunktirLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            PunktirLiveActivityView(context: context)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .widgetURL(tripDeepLink(context.attributes.tripID))
        } dynamicIsland: { context in
            let state = context.state
            let tint = state.tone.widgetColor
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(state.displayHeadline, systemImage: state.phaseSymbol)
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(tint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("\(context.attributes.originName) → \(context.attributes.destinationName)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.gray)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if state.style == .transit, let arrival = state.lineEndDate ?? state.timerDate {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("прибытие")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(.gray)
                                .lineLimit(1)
                            Text(WidgetFormat.time(arrival))
                                .font(.system(.headline, design: .rounded, weight: .heavy))
                                .foregroundStyle(tint)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .frame(maxWidth: 110, alignment: .trailing)
                    } else if state.isCountdownStyle {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(state.countdownCaption)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(.gray)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                            WidgetCountdownText(
                                target: state.timerDate,
                                placeholder: state.timerDate == nil ? "—" : "Сейчас",
                                font: .system(.headline, design: .rounded, weight: .heavy),
                                color: tint
                            )
                        }
                        .frame(maxWidth: 130, alignment: .trailing)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 7) {
                        if state.style == .transit, state.hasTransitLine {
                            WidgetTransitLine(
                                startName: state.lineStartName,
                                endName: state.lineEndName,
                                startDate: state.lineStartDate,
                                endDate: state.lineEndDate,
                                progress: state.lineProgress,
                                tint: tint
                            )
                        } else if !state.displayDetail.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(state.displayDetail)
                                    .font(.system(.caption, design: .rounded, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.8)
                                Spacer(minLength: 4)
                                if state.style == .transfer, let departure = state.timerDate {
                                    Text(WidgetFormat.time(departure))
                                        .font(.system(.caption, design: .rounded, weight: .bold))
                                        .foregroundStyle(tint)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                }
                            }
                        }

                        HStack(spacing: 6) {
                            Label(
                                state.isLiveData ? "Расписание: live" : "Расписание: снимок или кэш",
                                systemImage: state.isLiveData ? "dot.radiowaves.left.and.right" : "clock.arrow.circlepath"
                            )
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(state.isLiveData ? WidgetPalette.positive : .gray)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            Spacer(minLength: 4)
                            if context.isStale {
                                Label("Устарело", systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(WidgetPalette.warning)
                                    .lineLimit(1)
                            }
                        }

                        Label(state.gpsStateText, systemImage: "location.fill")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.gray)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            } compactLeading: {
                Image(systemName: state.phaseSymbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(tint)
                    .accessibilityLabel(state.displayHeadline)
            } compactTrailing: {
                if state.style == .transit, let arrival = state.lineEndDate ?? state.timerDate {
                    Text(WidgetFormat.time(arrival))
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(tint)
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(maxWidth: 48)
                        .accessibilityLabel("Прибытие в \(WidgetFormat.time(arrival))")
                } else if state.isCountdownStyle {
                    Text(WidgetFormat.compactCountdown(until: state.timerDate))
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(tint)
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(maxWidth: 48)
                        .accessibilityLabel(state.countdownCaption)
                } else {
                    Image(systemName: state.style == .completed ? "flag.checkered" : "tram.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(tint)
                        .accessibilityLabel(state.displayHeadline)
                }
            } minimal: {
                Image(systemName: state.phaseSymbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(tint)
                    .accessibilityLabel("\(state.displayHeadline). \(state.isLiveData ? "Расписание: live" : "Расписание: снимок или кэш")")
            }
            .widgetURL(tripDeepLink(context.attributes.tripID))
            .keylineTint(tint)
        }
    }
}

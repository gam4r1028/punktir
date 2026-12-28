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
    static let accent = Color(red: 0.20, green: 0.52, blue: 1.0)
    static let cyan = Color(red: 0.25, green: 0.80, blue: 1.0)
    static let positive = Color(red: 0.22, green: 0.82, blue: 0.58)
    static let warning = Color(red: 1.0, green: 0.72, blue: 0.30)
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
            Text(timerInterval: Date()...target, countsDown: true, showsHours: showsHours)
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

// MARK: - Lock screen

/// Экран блокировки: этап, источник расписания (live или снимок/кэш), честная
/// пометка устаревших данных, ближайшее событие, таймер, прогресс и GPS.
struct PunktirLiveActivityView: View {
    let context: ActivityViewContext<TripActivityAttributes>

    private var state: TripActivityAttributes.ContentState { context.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                HStack(alignment: .center, spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(WidgetPalette.accent.opacity(0.20))
                            .frame(width: 34, height: 34)
                        Image(systemName: state.phaseSymbol)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(WidgetPalette.accent)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.attributes.tripTitle)
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(state.phaseTitle)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 4) {
                    Label(
                        state.isLiveData ? "Расписание: live" : "Расписание: снимок или кэш",
                        systemImage: state.isLiveData ? "dot.radiowaves.left.and.right" : "clock.arrow.circlepath"
                    )
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(state.isLiveData ? WidgetPalette.positive : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityIdentifier("widget.dataSource")

                    if context.isStale {
                        Label("Данные устарели", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(WidgetPalette.warning)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .accessibilityIdentifier("widget.stale")
                    }
                }
            }

            Text("\(context.attributes.originName) → \(context.attributes.destinationName) · \(state.routeSummary)")
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.nextStopName)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    if let nextTime = state.nextStopTime {
                        Text("\(state.legLabel) · \(WidgetFormat.dateTime(nextTime))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    } else {
                        Text(state.legLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(state.countdownTitle)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    WidgetCountdownText(
                        target: state.countdownDate,
                        placeholder: state.countdownDate == nil ? "—" : "Сейчас",
                        font: .system(.title3, design: .rounded, weight: .heavy),
                        color: WidgetPalette.accent
                    )
                }
                .frame(maxWidth: 150, alignment: .trailing)
            }

            ProgressView(value: min(1, max(0, state.progress)))
                .progressViewStyle(.linear)
                .tint(WidgetPalette.accent)

            HStack(spacing: 8) {
                Label(state.gpsStateText, systemImage: "location.fill")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Text("Обновлено \(WidgetFormat.time(state.updatedAt))")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .contain)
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
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(state.phaseTitle, systemImage: state.phaseSymbol)
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(WidgetPalette.cyan)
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
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(state.countdownTitle)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.gray)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        WidgetCountdownText(
                            target: state.countdownDate,
                            placeholder: state.countdownDate == nil ? "—" : "Сейчас",
                            font: .system(.headline, design: .rounded, weight: .heavy),
                            color: .white,
                            showsHours: false
                        )
                    }
                    .frame(maxWidth: 130, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(state.nextStopName)
                                    .font(.system(.caption, design: .rounded, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.8)
                                Text(state.legLabel)
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.gray)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if let nextTime = state.nextStopTime {
                                Text(WidgetFormat.dateTime(nextTime))
                                    .font(.system(.caption2, design: .rounded, weight: .bold))
                                    .foregroundStyle(WidgetPalette.cyan)
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }
                        }

                        ProgressView(value: min(1, max(0, state.progress)))
                            .progressViewStyle(.linear)
                            .tint(WidgetPalette.cyan)

                        HStack(spacing: 6) {
                            Label(
                                state.isLiveData ? "Расписание: live" : "Расписание: снимок или кэш",
                                systemImage: state.isLiveData ? "dot.radiowaves.left.and.right" : "clock.arrow.circlepath"
                            )
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(state.isLiveData ? WidgetPalette.positive : .gray)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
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
                    .foregroundStyle(WidgetPalette.cyan)
                    .accessibilityLabel(state.phaseTitle)
            } compactTrailing: {
                Text(WidgetFormat.compactCountdown(until: state.countdownDate))
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(maxWidth: 48)
                    .accessibilityLabel(state.countdownTitle)
            } minimal: {
                Image(systemName: state.phaseSymbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(WidgetPalette.cyan)
                    .accessibilityLabel("\(state.phaseTitle). \(state.isLiveData ? "Расписание: live" : "Расписание: снимок или кэш")")
            }
            .widgetURL(tripDeepLink(context.attributes.tripID))
            .keylineTint(WidgetPalette.cyan)
        }
    }
}

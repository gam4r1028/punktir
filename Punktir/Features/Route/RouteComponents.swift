import SwiftUI

func stationShortName(_ id: String, stations: [Station]) -> String {
    stations.first(where: { $0.id == id })?.shortName ?? id
}

func stationFullName(_ id: String, stations: [Station]) -> String {
    stations.first(where: { $0.id == id })?.name ?? id
}

/// Компактная строка одного сегмента: время, станции, поезд и длительность.
/// Используется в карточках маршрутов, деталях и активном маршруте.
struct SegmentCompactRow: View {
    let segment: TrainSegment
    let stations: [Station]
    var dimmed: Bool = false
    var highlighted: Bool = false

    private var arrivesNextDay: Bool {
        !BelarusTime.sameDay(segment.departure, segment.arrival)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(DateFormatters.time.string(from: segment.departure))
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                    Text(stationShortName(segment.fromStationID, stations: stations))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 3) {
                    Image(systemName: segment.trainType.icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    HStack(spacing: 3) {
                        Circle()
                            .fill(Theme.accent)
                            .frame(width: 5, height: 5)
                        Rectangle()
                            .fill(Theme.strokeStrong)
                            .frame(height: 2)
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.system(size: 6))
                            .foregroundStyle(Theme.accent)
                    }
                }
                .frame(width: 46)
                .padding(.top, 3)
                .accessibilityHidden(true)

                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 3) {
                        Text(DateFormatters.time.string(from: segment.arrival))
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .monospacedDigit()
                        if arrivesNextDay {
                            Text("+1")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.warning)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(Theme.warning.opacity(0.14), in: Capsule())
                        }
                    }
                    Text(stationShortName(segment.toStationID, stations: stations))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            HStack(spacing: 6) {
                TagPill(text: "№\(segment.trainNumber)", icon: "tram.fill", tint: highlighted ? Theme.accent : Theme.accent)
                Text(segment.trainType.shortTitle)
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(DurationFormat.short(minutes: segment.durationMinutes))
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
        }
        .padding(11)
        .background(
            highlighted ? Theme.accent.opacity(0.10) : Theme.surfaceStrong.opacity(0.56),
            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(highlighted ? Theme.accent.opacity(0.35) : Theme.stroke, lineWidth: 1)
        }
        .opacity(dimmed ? 0.58 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Поезд номер \(segment.trainNumber), \(stationShortName(segment.fromStationID, stations: stations)) \(DateFormatters.time.string(from: segment.departure)), \(stationShortName(segment.toStationID, stations: stations)) \(DateFormatters.time.string(from: segment.arrival)), в пути \(DurationFormat.short(minutes: segment.durationMinutes))")
    }
}

struct TransferInfoRow: View {
    let hubName: String
    let layoverMinutes: Int
    let minimumTransferMinutes: Int

    private var isComfortable: Bool {
        layoverMinutes >= max(minimumTransferMinutes, 20)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.swap")
                .font(.caption.weight(.bold))
                .foregroundStyle(isComfortable ? Theme.positive : Theme.warning)
            VStack(alignment: .leading, spacing: 1) {
                Text("Пересадка в \(hubName)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Запас \(DurationFormat.short(minutes: layoverMinutes)) · минимум по поездке \(minimumTransferMinutes) мин")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 4)
            TagPill(
                text: isComfortable ? "Комфортно" : "Короткая",
                icon: isComfortable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                tint: isComfortable ? Theme.positive : Theme.warning
            )
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background((isComfortable ? Theme.positive : Theme.warning).opacity(0.09), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Направление маршрута: заголовок, сегменты и вставки о пересадках.
struct DirectionSummaryView: View {
    let title: String
    let date: Date
    let segments: [TrainSegment]
    let stations: [Station]
    let minimumTransferMinutes: Int
    var tint: Color = Theme.accent
    var dimmed: Bool = false
    var highlightedLegIndex: Int? = nil
    var legIndexOffset: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TagPill(
                    text: title,
                    icon: title == "Туда" ? "arrow.up.right.circle.fill" : "arrow.down.left.circle.fill",
                    tint: tint,
                    filled: true
                )
                Text(DateFormatters.dayWithWeekday.string(from: segments.first?.departure ?? date))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 4)
                if let first = segments.first, let last = segments.last {
                    Text(DurationFormat.short(minutes: max(0, Int(last.arrival.timeIntervalSince(first.departure) / 60))))
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                }
            }
            if segments.isEmpty {
                Text("Нет сегментов")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(segments.indices, id: \.self) { index in
                    let segment = segments[index]
                    SegmentCompactRow(
                        segment: segment,
                        stations: stations,
                        dimmed: dimmed,
                        highlighted: highlightedLegIndex == legIndexOffset + index
                    )
                    if index < segments.count - 1 {
                        let next = segments[index + 1]
                        TransferInfoRow(
                            hubName: stationShortName(segment.toStationID, stations: stations),
                            layoverMinutes: RouteOption.minutes(from: segment.arrival, to: next.departure),
                            minimumTransferMinutes: minimumTransferMinutes
                        )
                    }
                }
            }
        }
    }
}

/// Строка тарифа с честным отображением мест: если сайт не сообщил количество,
/// так и написано; если мест нет — это видно.
struct FareOptionRow: View {
    let fare: FareOption
    var compact: Bool = false

    private var isSoldOut: Bool {
        fare.seatsKnown && (fare.seats ?? 0) <= 0
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(fare.name.isEmpty ? "Тариф" : fare.name)
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(isSoldOut ? Theme.textTertiary : Theme.textPrimary)
                Text(fare.seatsDescription)
                    .font(.caption2)
                    .foregroundStyle(isSoldOut ? Theme.warning : Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(fare.price.map { Money.format($0) } ?? "Цена не указана")
                .font(.system(compact ? .footnote : .subheadline, design: .rounded, weight: .bold))
                .foregroundStyle(isSoldOut ? Theme.textTertiary : Theme.textPrimary)
                .monospacedDigit()
                .strikethrough(isSoldOut, color: Theme.textTertiary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Блок «что входит в сегмент»: класс поезда, наличие и тарифы.
struct SegmentFaresBlock: View {
    let segment: TrainSegment
    let stations: [Station]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                IconBadge(systemName: segment.trainType.icon, tint: Theme.accent, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Поезд №\(segment.trainNumber) · \(segment.trainType.shortTitle)")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    if !segment.title.isEmpty {
                        Text(segment.title)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            SegmentCompactRow(segment: segment, stations: stations)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(segment.fares.indices, id: \.self) { index in
                    FareOptionRow(fare: segment.fares[index])
                    if index < segment.fares.count - 1 {
                        HairlineDivider()
                    }
                }
                if segment.fares.isEmpty {
                    Text("Тарифы и наличие мест не предоставлены источником.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(12)
            .background(Theme.surfaceMuted.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                Text(segment.availabilitySummary)
            }
            .font(.caption2)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            if !segment.daysDescription.isEmpty {
                Text("Дни курсирования: \(segment.daysDescription)")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

import SwiftUI

/// Та же фазовая модель, что у Live Activity: один этап, одно главное время.
struct JourneyStatusCard: View {
    let trip: Trip
    let now: Date
    @EnvironmentObject private var appState: AppState

    private var state: TripActivityAttributes.ContentState {
        TripActivityContentBuilder.content(for: trip, stations: appState.allStations, now: now)
    }

    private var tint: Color {
        switch state.tone {
        case .neutral: return .secondary
        case .accent: return Theme.accent
        case .violet: return Theme.violet
        case .warning: return Theme.warning
        case .positive: return Theme.positive
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let warning = trip.scheduleWarning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(Theme.warning)
            }
            HStack {
                Label(state.headline, systemImage: state.phaseSymbol)
                    .font(.headline).foregroundStyle(tint)
                    .accessibilityIdentifier("journey.phaseTitle")
                Spacer(minLength: 0)
            }
            if let date = state.timerDate {
                if state.style == .transit || state.style == .preparation {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(DateFormatters.time.string(from: date))
                            .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .accessibilityIdentifier("journey.countdown")
                        Text(state.style == .transit ? "Прибытие по расписанию" : "Отправление поезда")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else if date > now {
                    Text(timerInterval: now...date, countsDown: true)
                        .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                        .accessibilityIdentifier("journey.countdown")
                } else {
                    Text("Время отправляться").font(.title2.weight(.semibold))
                }
            }
            if state.style == .transit,
               let start = state.lineStartDate, let end = state.lineEndDate, end > start {
                VStack(spacing: 10) {
                    ProgressView(timerInterval: start...end, countsDown: false)
                        .labelsHidden().tint(tint)
                    HStack {
                        Text(state.lineStartName)
                        Spacer()
                        Text(state.lineEndName)
                    }.font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(state.detailLine).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(state.tone == .neutral ? Theme.surfaceMuted : tint.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

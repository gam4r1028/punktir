import SwiftUI

/// Список станций: встроенные проверенные станции и пользовательские. Любую
/// станцию можно показать на карте (если есть активная поездка); свои станции
/// можно добавлять, редактировать и удалять, если они не используются.
struct StationsSettingsSection: View {
    let onAdd: () -> Void
    let onEdit: (Station) -> Void
    let onShowOnMap: (Station) -> Void
    let onDelete: (Station) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    private var stations: [Station] { appState.allStations }

    private var hasActiveTrip: Bool { appState.activeTrip != nil }

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Станции",
                    subtitle: "Встроенные станции и ваши собственные для маршрутов и карты",
                    icon: "tram.fill"
                )

                if !hasActiveTrip {
                    NoticeBanner(
                        text: "Сейчас нет активной поездки, поэтому кнопки «На карте» недоступны. Создайте или выберите поездку на вкладке «Маршрут», чтобы открыть станцию на карте.",
                        icon: "map",
                        tint: Theme.warning,
                        actionTitle: "К маршруту",
                        action: {
                            appState.selectedTab = .route
                            dismiss()
                        }
                    )
                }

                Button {
                    onAdd()
                } label: {
                    Label("Добавить станцию", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .prominentAction()
                .accessibilityIdentifier("settings.addStation")

                ForEach(Array(stations.indices), id: \.self) { index in
                    stationRow(station: stations[index], index: index)
                    if index < stations.count - 1 {
                        HairlineDivider()
                    }
                }

                Text("Встроенные станции: названия, экспресс-коды, ESR и координаты взяты из официальных источников и используются для запросов к pass.rw.by и расчёта на карте. Пользовательские станции вы заполняете сами; приложение не проверяет их существование на сайте БЖД. Если станция используется в поездке или сохранённом расписании, удалить её нельзя.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func stationRow(station: Station, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(
                    systemName: station.isCustom ? "mappin.and.ellipse" : "tram.fill",
                    tint: station.isCustom ? Theme.violet : Theme.accent,
                    size: 40
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(station.name)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(station.city)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    FlowLayout(spacing: 6) {
                        TagPill(text: "Экспресс \(station.expressCode)", icon: "number", tint: Theme.accent)
                        if let esr = station.esrCode, !esr.isEmpty {
                            TagPill(text: "ESR \(esr)", icon: "barcode", tint: Theme.textSecondary)
                        }
                        TagPill(
                            text: station.isCustom ? "Моя станция" : "Проверенная",
                            icon: station.isCustom ? "person.fill" : "checkmark.seal.fill",
                            tint: station.isCustom ? Theme.violet : Theme.positive
                        )
                    }
                }
                Spacer(minLength: 0)
            }

            FlowLayout(spacing: 8) {
                ChipActionButton(title: "На карте", icon: "map.fill", tint: hasActiveTrip ? Theme.accent : Theme.textTertiary) {
                    guard hasActiveTrip else { return }
                    onShowOnMap(station)
                }
                .disabled(!hasActiveTrip)
                .opacity(hasActiveTrip ? 1 : 0.55)
                .accessibilityIdentifier("settings.station.map.\(index)")

                if station.isCustom {
                    ChipActionButton(title: "Изменить", icon: "pencil", tint: Theme.accent) {
                        onEdit(station)
                    }
                    .accessibilityIdentifier("settings.station.edit.\(index)")

                    ChipActionButton(title: "Удалить", icon: "trash", tint: Theme.danger, role: .destructive) {
                        onDelete(station)
                    }
                    .accessibilityIdentifier("settings.station.delete.\(index)")
                }
            }

            Text(String(format: "Координаты: %.5f, %.5f", station.latitude, station.longitude))
                .font(.caption2)
                .foregroundStyle(Theme.textTertiary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .contain)
    }
}

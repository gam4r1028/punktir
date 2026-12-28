import SwiftUI

/// Настройки карты: слой, объёмные здания, категории поиска мест и приложение
/// для перехода к пешему маршруту. Данные мест по-прежнему берутся только из MapKit.
struct MapSettingsSection: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Карта и навигатор",
                    subtitle: "Вид карты, категории поиска и приложение для маршрута",
                    icon: "map.fill"
                )

                HStack(spacing: 10) {
                    Label("Слой карты", systemImage: "square.3.layers.3d")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    Picker("Слой карты", selection: settingsBinding(\.mapLayer, in: appState)) {
                        ForEach(MapLayerMode.allCases) { layer in
                            Text(layer.title).tag(layer)
                        }
                    }
                    .labelsHidden()
                    .tint(Theme.accent)
                    .accessibilityIdentifier("settings.mapLayer")
                }

                ToggleRow(
                    title: "Объёмные здания",
                    subtitle: "Реалистичная высота зданий на стандартной, спутниковой и гибридной карте.",
                    icon: "building.2.fill",
                    isOn: settingsBinding(\.mapBuildings3D, in: appState)
                )
                .accessibilityIdentifier("settings.mapBuildings3D")

                HairlineDivider()

                Text("Категории мест рядом")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Поиск в городском режиме идёт только по выбранным категориям. Отключённые категории не запрашиваются у MapKit.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 8) {
                    ForEach(PlaceCategory.cityFilters) { category in
                        let enabled = appState.settings.mapEnabledCategories.contains(category)
                        FilterChip(title: category.title, icon: category.icon, isSelected: enabled, tint: category.tint) {
                            toggleCategory(category)
                        }
                        .accessibilityIdentifier("settings.mapCategory.\(category.rawValue)")
                    }
                }
                if appState.settings.mapEnabledCategories.isEmpty {
                    NoticeBanner(
                        text: "Все категории выключены. В городском режиме карта не будет искать места, пока вы не включите хотя бы одну категорию.",
                        icon: "mappin.slash",
                        tint: Theme.warning
                    )
                }

                HairlineDivider()

                HStack(spacing: 10) {
                    Label("Навигатор для пеших маршрутов", systemImage: "location.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    Picker("Навигатор", selection: settingsBinding(\.navigatorApp, in: appState)) {
                        ForEach(NavigatorApp.allCases) { app in
                            Text(app.title).tag(app)
                        }
                    }
                    .labelsHidden()
                    .tint(Theme.accent)
                    .accessibilityIdentifier("settings.navigatorApp")
                }

                Text(appState.settings.navigatorApp == .apple
                     ? "Маршрут откроется в Apple Maps в режиме ходьбы. Приложение не отслеживает движение по этому маршруту."
                     : "Маршрут откроется в приложении Google Maps, если оно установлено; иначе — в браузере на сайте Google Maps. Приложение не отслеживает движение по этому маршруту.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Места, адреса, телефоны и сайты приходят из MapKit. Рейтинги, часы работы и фотографии не выдумываются: если MapKit их не вернул, карточка места честно об этом сообщает. Без интернета доступны сохранённые избранные места и план прогулки.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func toggleCategory(_ category: PlaceCategory) {
        var set = appState.settings.mapEnabledCategories
        if set.contains(category) {
            set.remove(category)
        } else {
            set.insert(category)
        }
        appState.settings.mapEnabledCategories = set
        Haptics.selection(enabled: appState.settings.hapticsEnabled)
    }
}

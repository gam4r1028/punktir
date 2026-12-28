import SwiftUI

/// Карточка места из MapKit. Показывает только те данные, которые реально
/// вернул источник: рейтинг, часы и фото не придумываются. Действия избранного,
/// плана прогулки и перехода в навигатор работают только при наличии поездки.
struct PlaceDetailSheet: View {
    let place: Place
    let tripID: UUID?
    let onShowOnMap: (Place) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var showSaveSheet = false

    private var trip: Trip? {
        guard let tripID else { return nil }
        return appState.trip(id: tripID)
    }

    private var isFavorite: Bool {
        guard let tripID else { return false }
        return appState.isFavoritePlace(tripID: tripID, placeID: place.id)
    }

    private var isInWalkPlan: Bool {
        trip?.walkPlan.contains(where: { $0.placeID == place.id }) ?? false
    }

    private var distanceText: String? {
        guard let destinationID = trip?.destinationStationID,
              let destination = appState.station(id: destinationID) else { return nil }
        return GeoMath.formatDistance(GeoMath.distanceMeters(from: destination.coordinate, to: place.coordinate))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerCard
                    sourceCard
                    actionsCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle(place.category.singularTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("placeDetail.done")
                }
            }
            .sheet(isPresented: $showSaveSheet) {
                if let tripID {
                    SavePlaceSheet(place: place, tripID: tripID)
                        .environmentObject(appState)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Header

    private var headerCard: some View {
        CardShell(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    IconBadge(systemName: place.category.icon, tint: place.category.tint, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(place.name)
                            .font(.system(.title2, design: .rounded, weight: .heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(place.address)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                FlowLayout(spacing: 6) {
                    TagPill(text: place.category.singularTitle, icon: place.category.icon, tint: place.category.tint)
                    if let distanceText {
                        TagPill(text: "От вокзала \(distanceText)", icon: "tram.fill", tint: Theme.accent)
                    }
                    if isFavorite {
                        TagPill(text: "В избранном", icon: "star.fill", tint: Theme.warning)
                    }
                    if isInWalkPlan {
                        TagPill(text: "В плане прогулки", icon: "figure.walk", tint: Theme.positive)
                    }
                }

                if let phone = place.phone, !phone.isEmpty {
                    Link(destination: phoneURL(phone)) {
                        DetailRow(title: "Телефон", value: phone, icon: "phone.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("placeDetail.phone")
                }
                if let website = place.website, !website.isEmpty, let url = URL(string: website) {
                    Link(destination: url) {
                        DetailRow(title: "Сайт", value: website, icon: "safari.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("placeDetail.website")
                }
                if let rating = place.rating {
                    DetailRow(title: "Рейтинг MapKit", value: String(format: "%.1f", rating), icon: "star.fill")
                }
                if let hours = place.openingHours, !hours.isEmpty {
                    DetailRow(title: "Часы работы", value: hours, icon: "clock.fill")
                }
                DetailRow(
                    title: "Координаты",
                    value: String(format: "%.5f, %.5f", place.latitude, place.longitude),
                    icon: "mappin.and.ellipse"
                )
            }
        }
    }

    private var sourceCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(
                    title: "Что известно о месте",
                    subtitle: "Данные приходят из ответа MapKit",
                    icon: "info.circle.fill"
                )
                Text("Рейтинг, часы работы и фотографии не выдумываются: если MapKit их не вернул, здесь они не показываются. Адрес, телефон и сайт — из карточки места MapKit; перед визитом стоит уточнить актуальность по телефону или на сайте.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if place.rating == nil, place.openingHours == nil {
                    NoticeBanner(
                        text: "MapKit не вернул рейтинг и часы работы для этого места.",
                        icon: "questionmark.circle.fill",
                        tint: Theme.textSecondary
                    )
                }
            }
        }
    }

    // MARK: - Actions

    private var actionsCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Действия", icon: "hand.tap.fill")

                if tripID == nil {
                    NoticeBanner(
                        text: "Нет активной поездки: избранное, план прогулки и сохранение недоступны. Создайте или выберите поездку на вкладке «Маршрут».",
                        icon: "exclamationmark.triangle.fill",
                        tint: Theme.warning
                    )
                }

                Button {
                    Haptics.selection(enabled: appState.settings.hapticsEnabled)
                    onShowOnMap(place)
                    dismiss()
                } label: {
                    Label("Показать на карте", systemImage: "map.fill")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("placeDetail.showOnMap")

                Button {
                    Haptics.impact(enabled: appState.settings.hapticsEnabled, style: .light)
                    MapService.openDirections(
                        latitude: place.latitude,
                        longitude: place.longitude,
                        name: place.name,
                        app: appState.settings.navigatorApp
                    )
                } label: {
                    Label("Маршрут в \(appState.settings.navigatorApp.title)", systemImage: "location.fill")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("placeDetail.navigate")

                if let tripID {
                    Button {
                        Haptics.impact(enabled: appState.settings.hapticsEnabled, style: .light)
                        appState.toggleFavoritePlace(tripID: tripID, place: place)
                    } label: {
                        Label(isFavorite ? "Убрать из избранного" : "В избранное", systemImage: isFavorite ? "star.slash.fill" : "star.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("placeDetail.favorite")

                    Button {
                        Haptics.impact(enabled: appState.settings.hapticsEnabled, style: .light)
                        appState.addPlaceToWalkPlan(tripID: tripID, place: place)
                    } label: {
                        Label(isInWalkPlan ? "Уже в плане прогулки" : "Добавить в план прогулки", systemImage: isInWalkPlan ? "checkmark.circle.fill" : "figure.walk")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .disabled(isInWalkPlan)
                    .accessibilityIdentifier("placeDetail.addToWalk")

                    Button {
                        Haptics.selection(enabled: appState.settings.hapticsEnabled)
                        showSaveSheet = true
                    } label: {
                        Label("Сохранить место", systemImage: "bookmark.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("placeDetail.save")
                }

                Text("Переход в навигатор откроет выбранное приложение (\(appState.settings.navigatorApp.title)) с пешим маршрутом до точки. Его можно сменить в настройках.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func phoneURL(_ phone: String) -> URL {
        let allowed = CharacterSet(charactersIn: "+0123456789")
        let cleaned = phone.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
        return URL(string: "tel://\(cleaned)") ?? URL(string: "tel://")!
    }
}

import SwiftUI
import MapKit
import CoreLocation

extension PlaceCategory {
    var tint: Color {
        switch self {
        case .mall: return Theme.accent
        case .shop: return Theme.cyan
        case .gifts: return Theme.violet
        case .cafe: return Theme.warning
        case .restaurant: return Theme.danger
        case .snack: return Theme.warning
        case .park: return Theme.positive
        case .sight: return Theme.violet
        case .station: return Theme.accentDeep
        case .stop: return Theme.textSecondary
        }
    }
}

enum MapDisplayMode: String, CaseIterable, Identifiable, Hashable {
    case city
    case route

    var id: String { rawValue }

    var title: String {
        switch self {
        case .city: return "Город"
        case .route: return "Маршрут"
        }
    }

    var icon: String {
        switch self {
        case .city: return "building.2.fill"
        case .route: return "point.topleft.down.to.point.bottomright.curvepath.fill"
        }
    }
}

/// Вкладка «Карта»: городской режим с поиском мест через MapKit, честным
/// отображением отсутствующих рейтингов/часов/фото, избранным, планом прогулки
/// с пешими маршрутами MapKit и обратным отсчётом до вокзала.
struct CityMapTabView: View {
    @EnvironmentObject private var appState: AppState

    @State private var mode: MapDisplayMode = .city
    @State private var camera: MapCameraPosition = .automatic
    @State private var searchRadius: Double = 3500
    @State private var searchNonce = 0
    @State private var places: [Place] = []
    @State private var searchErrors: [String] = []
    @State private var isSearching = false
    @State private var lastSearchAt: Date?
    @State private var focusedPlaceID: String?
    @State private var highlightedStationID: String?

    @State private var detailPlace: Place?
    @State private var saveTarget: Place?
    @State private var showWalkPlan = false
    @State private var showSettings = false

    @State private var walkRoutes: [WalkRoute] = []
    @State private var walkFallbackLegs: [WalkFallbackLeg] = []
    @State private var walkRoutesLoading = false
    @State private var walkRoutesNote: String?
    @State private var walkRoutesNonce = 0

    private let radiusOptions: [Double] = [1500, 3500, 6000]

    var body: some View {
        Group {
            if let trip = appState.activeTrip {
                content(trip)
            } else {
                noTripContent
            }
        }
        .sheet(item: $detailPlace) { place in
            PlaceDetailSheet(
                place: place,
                tripID: appState.activeTripID,
                onShowOnMap: { target in showOnMap(target) }
            )
            .environmentObject(appState)
        }
        .sheet(item: $saveTarget) { place in
            if let tripID = appState.activeTripID {
                SavePlaceSheet(place: place, tripID: tripID)
                    .environmentObject(appState)
            }
        }
        .sheet(isPresented: $showWalkPlan) {
            if let tripID = appState.activeTripID {
                WalkPlanSheet(tripID: tripID)
                    .environmentObject(appState)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(appState)
        }
        .onAppear {
            handleTargetIfNeeded()
            applyCamera()
        }
        .onChange(of: appState.activeTripID) { _, _ in
            places = []
            searchErrors = []
            lastSearchAt = nil
            focusedPlaceID = nil
            walkRoutes = []
            walkFallbackLegs = []
            walkRoutesNote = nil
            handleTargetIfNeeded()
            applyCamera()
        }
        .onChange(of: appState.mapTargetStationID) { _, _ in
            handleTargetIfNeeded()
            applyCamera()
        }
        .onChange(of: appState.customStations) { _, _ in applyCamera() }
    }

    // MARK: - Content

    private func content(_ trip: Trip) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(trip)
                modePicker
                if mode == .city, cityCenter(for: trip) == nil {
                    Text("Не удалось определить координаты этой станции. Расписание и напоминания доступны.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                mapCard(trip)
                if mode == .route {
                    routeSchemeCard(trip)
                } else {
                    searchControls
                    placesSection(trip)
                    favoritesSection(trip)
                }
                returnCard(trip)
                walkPlanCard(trip)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 28)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            appState.reconcilePhases()
            searchNonce += 1
            walkRoutesNonce += 1
        }
        .task(id: searchKey) {
            await runSearch(searchKey)
        }
        .task(id: walkRouteKey) {
            await loadWalkRoutes(walkRouteKey)
        }
    }

    private var noTripContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                EmptyStateCard(
                    icon: "map.fill",
                    title: "Карта города появится после выбора поездки",
                    message: "Создайте поездку и выберите маршрут — карта покажет город назначения, вокзал, места рядом, план прогулки и обратный отсчёт до поезда домой.",
                    actionTitle: "К маршруту",
                    action: { appState.selectedTab = .route }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Header & mode

    private func header(_ trip: Trip) -> some View {
        let city = appState.station(id: trip.destinationStationID)?.city
            ?? appState.stationName(id: trip.destinationStationID)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("КАРТА ГОРОДА")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(Theme.textTertiary)
                Text(city)
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(trip.title) · \(trip.phase.title)")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            CircleIconButton(systemName: "gearshape.fill", accessibilityLabel: "Настройки карты") {
                showSettings = true
            }
            .accessibilityIdentifier("map.openSettings")
        }
    }

    private var modePicker: some View {
        FlowLayout(spacing: 8) {
            ForEach(MapDisplayMode.allCases) { item in
                FilterChip(title: item.title, icon: item.icon, isSelected: mode == item) {
                    selectMode(item)
                }
                .accessibilityIdentifier("map.mode.\(item.rawValue)")
            }
        }
    }

    private func selectMode(_ newMode: MapDisplayMode) {
        guard newMode != mode else { return }
        Haptics.selection(enabled: appState.settings.hapticsEnabled)
        mode = newMode
        focusedPlaceID = nil
        applyCamera()
    }

    // MARK: - Map

    private var isGPSAuthorized: Bool {
        let status = appState.gpsState.authorizationStatus
        return status == .authorizedWhenInUse || status == .authorizedAlways
    }

    private var mapStyle: MapStyle {
        let elevation: MapStyle.Elevation = appState.settings.mapBuildings3D ? .realistic : .flat
        switch appState.settings.mapLayer {
        case .standard:
            return .standard(elevation: elevation, pointsOfInterest: .excludingAll)
        case .imagery:
            return .imagery(elevation: elevation)
        case .hybrid:
            return .hybrid(elevation: elevation)
        }
    }

    private func mapCard(_ trip: Trip) -> some View {
        let walkStops = trip.sortedWalkPlan
        return Map(position: $camera, interactionModes: [.pan, .zoom, .rotate]) {
            if isGPSAuthorized {
                UserAnnotation()
            }
            if mode == .city {
                if let destination = appState.station(id: trip.destinationStationID), destination.hasValidCoordinate {
                    Marker("Вокзал · \(destination.shortName)", systemImage: "tram.fill", coordinate: destination.coordinate)
                        .tint(Theme.accent)
                }
                ForEach(displayedPlaces) { place in
                    Annotation("", coordinate: place.coordinate, anchor: .center) {
                        placePin(place, trip: trip)
                    }
                }
                ForEach(walkStops) { stop in
                    Annotation("", coordinate: stop.coordinate, anchor: .center) {
                        walkStopPin(stop, all: walkStops)
                    }
                }
                ForEach(walkRoutes) { route in
                    MapPolyline(coordinates: route.coordinates)
                        .stroke(Theme.positive, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
                ForEach(walkFallbackLegs) { leg in
                    MapPolyline(coordinates: leg.coordinates)
                        .stroke(Theme.positive.opacity(0.75), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [3, 7]))
                }
            } else {
                if routeCoordinates(for: trip).count > 1 {
                    MapPolyline(coordinates: routeCoordinates(for: trip))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round, dash: [10, 8]))
                }
                ForEach(routeStations(for: trip)) { station in
                    Marker(
                        station.shortName,
                        systemImage: stationSymbol(station, trip: trip),
                        coordinate: station.coordinate
                    )
                    .tint(stationTint(station, trip: trip))
                }
                ForEach(walkStops) { stop in
                    Annotation("", coordinate: stop.coordinate, anchor: .center) {
                        walkStopPin(stop, all: walkStops)
                    }
                }
            }
        }
        .mapStyle(mapStyle)
        .frame(height: 360)
        .overlay(alignment: .topTrailing) {
            if mode == .city {
                radiusMenu
                    .padding(10)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let legendText {
                Text(legendText)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .glassSurface(in: Capsule())
                    .padding(10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        }
        .shadow(color: Theme.accent.opacity(0.14), radius: 16, y: 8)
    }

    private var legendText: String? {
        switch mode {
        case .route:
            return "Пунктир — схема между станциями, не трек путей"
        case .city:
            if walkRoutesLoading || !walkRoutes.isEmpty || !walkFallbackLegs.isEmpty {
                return "Зелёная линия — пеший маршрут MapKit или оценка по прямой"
            }
            return nil
        }
    }

    private var radiusMenu: some View {
        Menu {
            ForEach(radiusOptions, id: \.self) { option in
                Button {
                    searchRadius = option
                    applyCamera()
                } label: {
                    Label(radiusTitle(option), systemImage: Int(option) == Int(searchRadius) ? "checkmark.circle.fill" : "circle")
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "scope")
                    .font(.caption.weight(.bold))
                Text(radiusTitle(searchRadius))
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .glassSurface(in: Capsule(), interactive: true)
        }
        .accessibilityLabel("Радиус поиска мест")
        .accessibilityIdentifier("map.radius")
    }

    private func radiusTitle(_ value: Double) -> String {
        if value < 1000 { return "\(Int(value)) м" }
        let km = value / 1000
        return km == km.rounded() ? "\(Int(km)) км" : String(format: "%.1f км", km)
    }

    private func placePin(_ place: Place, trip: Trip) -> some View {
        let focused = focusedPlaceID == place.id
        let favorite = trip.favoritePlaces.contains(where: { $0.id == place.id })
        let side: CGFloat = focused ? 40 : 32
        return Button {
            Haptics.selection(enabled: appState.settings.hapticsEnabled)
            detailPlace = place
        } label: {
            ZStack {
                Circle()
                    .fill(place.category.tint)
                    .frame(width: side, height: side)
                Image(systemName: place.category.icon)
                    .font(.system(size: focused ? 16 : 13, weight: .bold))
                    .foregroundStyle(.white)
            }
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
            .shadow(color: Color.black.opacity(0.3), radius: 4, y: 2)
            .overlay(alignment: .topTrailing) {
                if favorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.warning)
                        .padding(3)
                        .background(Color.white, in: Circle())
                        .offset(x: 6, y: -6)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(place.category.singularTitle): \(place.name)")
        .accessibilityIdentifier("map.pin.\(place.id)")
    }

    private func walkStopPin(_ stop: WalkPlanStop, all: [WalkPlanStop]) -> some View {
        let number = (all.firstIndex(where: { $0.id == stop.id }) ?? 0) + 1
        let tint: Color = stop.isVisited ? Theme.positive : Theme.violet
        return ZStack {
            Circle()
                .fill(tint)
                .frame(width: 30, height: 30)
            if stop.isVisited {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(.white)
            } else {
                Text("\(number)")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            }
        }
        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
        .shadow(color: Color.black.opacity(0.3), radius: 4, y: 2)
        .accessibilityLabel("Остановка \(number): \(stop.name)\(stop.isVisited ? ", посещено" : "")")
    }

    private func stationSymbol(_ station: Station, trip: Trip) -> String {
        if station.id == trip.destinationStationID { return "flag.checkered" }
        if station.id == trip.originStationID { return "house.fill" }
        return "tram.fill"
    }

    private func stationTint(_ station: Station, trip: Trip) -> Color {
        if highlightedStationID == station.id { return Theme.warning }
        if station.id == trip.destinationStationID { return Theme.accent }
        if station.id == trip.originStationID { return Theme.violet }
        return Theme.textSecondary
    }

    // MARK: - Camera

    private func cityCenter(for trip: Trip) -> CLLocationCoordinate2D? {
        guard let station = appState.station(id: trip.destinationStationID), station.hasValidCoordinate else { return nil }
        return station.coordinate
    }

    private var citySpanDegrees: Double {
        max(0.02, searchRadius / 111_000 * 2.6)
    }

    private func placeRegion(_ place: Place) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: place.coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.014)
        )
    }

    private func routeCoordinates(for trip: Trip) -> [CLLocationCoordinate2D] {
        var result: [CLLocationCoordinate2D] = []
        if let route = trip.selectedRoute {
            for segment in route.allSegments {
                if let from = appState.station(id: segment.fromStationID), from.hasValidCoordinate {
                    result.append(from.coordinate)
                }
                if let to = appState.station(id: segment.toStationID), to.hasValidCoordinate {
                    result.append(to.coordinate)
                }
            }
        }
        if result.isEmpty {
            if let origin = appState.station(id: trip.originStationID), origin.hasValidCoordinate { result.append(origin.coordinate) }
            if let destination = appState.station(id: trip.destinationStationID), destination.hasValidCoordinate { result.append(destination.coordinate) }
        }
        if let target = highlightedStationID, let station = appState.station(id: target), station.hasValidCoordinate {
            result.append(station.coordinate)
        }
        return result
    }

    private func routeRegion(for trip: Trip) -> MKCoordinateRegion {
        let coordinates = routeCoordinates(for: trip)
        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 53.2, longitude: 30.2),
                span: MKCoordinateSpan(latitudeDelta: 2.2, longitudeDelta: 2.2)
            )
        }
        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude
        for coordinate in coordinates {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.6, 0.14),
            longitudeDelta: max((maxLon - minLon) * 1.5, 0.14)
        )
        return MKCoordinateRegion(center: center, span: span)
    }

    private func applyCamera() {
        guard let trip = appState.activeTrip else { return }
        switch mode {
        case .city:
            if let place = places.first(where: { $0.id == focusedPlaceID }) {
                camera = .region(placeRegion(place))
                return
            }
            guard let center = cityCenter(for: trip) else { return }
            let span = MKCoordinateSpan(latitudeDelta: citySpanDegrees, longitudeDelta: citySpanDegrees * 1.25)
            camera = .region(MKCoordinateRegion(center: center, span: span))
        case .route:
            camera = .region(routeRegion(for: trip))
        }
    }

    /// Станция из настроек: город назначения открывается в городском режиме,
    /// остальные — в режиме маршрута с подсветкой выбранной станции.
    private func handleTargetIfNeeded() {
        guard let id = appState.mapTargetStationID, let station = appState.station(id: id) else { return }
        let isDestination = appState.activeTrip?.destinationStationID == station.id
        mode = isDestination ? .city : .route
        highlightedStationID = station.id
        focusedPlaceID = nil
        appState.mapTargetStationID = nil
    }

    private func showOnMap(_ place: Place) {
        focusedPlaceID = place.id
        mode = .city
        camera = .region(placeRegion(place))
    }

    // MARK: - Search

    private struct PlaceSearchKey: Hashable {
        var active: Bool
        var centerLat: Double
        var centerLon: Double
        var cityName: String
        var radius: Double
        var categories: [String]
        var nonce: Int
    }

    private var enabledCategories: [PlaceCategory] {
        PlaceCategory.cityFilters.filter { appState.settings.mapEnabledCategories.contains($0) }
    }

    private var cityName: String {
        guard let trip = appState.activeTrip else { return "" }
        return appState.station(id: trip.destinationStationID)?.city
            ?? appState.stationName(id: trip.destinationStationID)
    }

    private var searchKey: PlaceSearchKey {
        let trip = appState.activeTrip
        let center = trip.flatMap { cityCenter(for: $0) }
        return PlaceSearchKey(
            active: trip != nil && center != nil,
            centerLat: center?.latitude ?? 0,
            centerLon: center?.longitude ?? 0,
            cityName: cityName,
            radius: searchRadius,
            categories: enabledCategories.map(\.rawValue),
            nonce: searchNonce
        )
    }

    private var displayedPlaces: [Place] {
        let allowed = Set(enabledCategories)
        let filtered = places.filter { allowed.contains($0.category) }
        guard let trip = appState.activeTrip, let center = cityCenter(for: trip) else {
            return filtered
        }
        return MapService.sortedByDistance(filtered, from: center)
    }

    private func runSearch(_ key: PlaceSearchKey) async {
        // Переключение на вкладку «Маршрут» не стирает уже найденные места.
        guard key.active, !key.categories.isEmpty else {
            isSearching = false
            if appState.activeTrip == nil || key.categories.isEmpty {
                places = []
                searchErrors = []
                lastSearchAt = nil
            }
            return
        }
        isSearching = true
        // Небольшая задержка объединяет быстрые переключения категорий в один запрос.
        do {
            try await Task.sleep(nanoseconds: 500_000_000)
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        let categories = PlaceCategory.cityFilters.filter { key.categories.contains($0.rawValue) }
        let center = CLLocationCoordinate2D(latitude: key.centerLat, longitude: key.centerLon)
        let result = await MapService().search(
            categories: categories,
            center: center,
            radius: key.radius,
            cityName: key.cityName
        )
        guard !Task.isCancelled else { return }
        places = result.places
        searchErrors = result.errors
        isSearching = false
        lastSearchAt = Date()
    }

    private var searchControls: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Что искать рядом")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(searchStatusText)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    Button {
                        searchNonce += 1
                        Haptics.selection(enabled: appState.settings.hapticsEnabled)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 40, height: 40)
                            .background(Theme.accent.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Обновить поиск мест")
                    .accessibilityIdentifier("map.search.refresh")
                }

                FlowLayout(spacing: 8) {
                    ForEach(PlaceCategory.cityFilters) { category in
                        let enabled = appState.settings.mapEnabledCategories.contains(category)
                        FilterChip(title: category.title, icon: category.icon, isSelected: enabled, tint: category.tint) {
                            toggleCategory(category)
                        }
                        .accessibilityIdentifier("map.category.\(category.rawValue)")
                    }
                }

                if isSearching {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(Theme.accent)
                        Text("Ищем места через MapKit…")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        Spacer(minLength: 0)
                    }
                }
                if let lastSearchAt, !isSearching, searchErrors.isEmpty {
                    Text("Обновлено в \(DateFormatters.time.string(from: lastSearchAt)) · радиус \(radiusTitle(searchRadius))")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .monospacedDigit()
                }
                if enabledCategories.isEmpty {
                    NoticeBanner(
                        text: "Все категории выключены. Включите хотя бы одну, чтобы искать места рядом, или измените набор в настройках.",
                        icon: "mappin.slash",
                        tint: Theme.warning
                    )
                }
                if !searchErrors.isEmpty {
                    NoticeBanner(
                        text: "Часть категорий не загрузилась: \(searchErrors.joined(separator: "; ")). Проверьте подключение к сети и попробуйте обновить поиск.",
                        icon: "exclamationmark.triangle.fill",
                        tint: Theme.warning
                    )
                }
                Text("Места, адреса, телефоны и сайты берутся из ответа MapKit. Рейтинги, часы работы и фотографии не выдумываются: если MapKit их не вернул, они не показываются. Без сети доступны избранное и план прогулки.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var searchStatusText: String {
        if isSearching { return "Поиск мест по выбранным категориям…" }
        if enabledCategories.isEmpty { return "Категории не выбраны" }
        if let lastSearchAt {
            return "Найдено: \(displayedPlaces.count) · обновлено \(DateFormatters.time.string(from: lastSearchAt))"
        }
        return "Поиск ещё не выполнялся"
    }

    private func toggleCategory(_ category: PlaceCategory) {
        var set = appState.settings.mapEnabledCategories
        if set.contains(category) { set.remove(category) } else { set.insert(category) }
        appState.settings.mapEnabledCategories = set
        Haptics.selection(enabled: appState.settings.hapticsEnabled)
    }

    // MARK: - Places list

    private func placesSection(_ trip: Trip) -> some View {
        let all = displayedPlaces
        let shown = Array(all.prefix(60))
        return CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Места рядом",
                    subtitle: all.isEmpty ? "Список появится после поиска" : "Найдено \(all.count) · сначала ближайшие к вокзалу",
                    icon: "mappin.and.ellipse"
                )
                if enabledCategories.isEmpty {
                    Text("Выберите категории выше, чтобы увидеть места.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                } else if isSearching, all.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.accent)
                        Text("Загружаем места из MapKit…")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else if all.isEmpty {
                    if lastSearchAt != nil {
                        NoticeBanner(
                            text: searchErrors.isEmpty
                                ? "MapKit не нашёл мест по выбранным категориям в этом радиусе. Увеличьте радиус на карте или включите другие категории."
                                : "MapKit не вернул мест: запросы завершились ошибкой. Проверьте сеть и обновите поиск.",
                            icon: "magnifyingglass",
                            tint: Theme.textSecondary
                        )
                    } else {
                        Text("Как только MapKit вернёт результаты, они появятся здесь списком и на карте.")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } else {
                    ForEach(Array(shown.indices), id: \.self) { index in
                        let place = shown[index]
                        placeRow(place, trip: trip, index: index)
                        if index < shown.count - 1 {
                            HairlineDivider()
                        }
                    }
                    if all.count > shown.count {
                        Text("Показаны первые \(shown.count) из \(all.count). Уточните радиус или категории, чтобы увидеть нужное место.")
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func placeRow(_ place: Place, trip: Trip, index: Int) -> some View {
        let favorite = trip.favoritePlaces.contains(where: { $0.id == place.id })
        let inPlan = trip.walkPlan.contains(where: { $0.placeID == place.id })
        let destination = appState.station(id: trip.destinationStationID)
        let distanceText: String? = destination.map {
            GeoMath.formatDistance(GeoMath.distanceMeters(from: $0.coordinate, to: place.coordinate))
        }
        return HStack(alignment: .top, spacing: 10) {
            Button {
                Haptics.selection(enabled: appState.settings.hapticsEnabled)
                detailPlace = place
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    IconBadge(systemName: place.category.icon, tint: place.category.tint, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(place.name)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(place.address)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        FlowLayout(spacing: 6) {
                            TagPill(text: place.category.singularTitle, tint: place.category.tint)
                            if let distanceText {
                                TagPill(text: "от вокзала \(distanceText)", icon: "tram.fill", tint: Theme.textSecondary)
                            }
                            if favorite {
                                TagPill(text: "В избранном", icon: "star.fill", tint: Theme.warning)
                            }
                            if inPlan {
                                TagPill(text: "В прогулке", icon: "figure.walk", tint: Theme.positive)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("map.place.\(index)")

            Button {
                saveTarget = place
            } label: {
                Image(systemName: favorite || inPlan ? "bookmark.fill" : "bookmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Theme.accent.opacity(0.11), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Сохранить место \(place.name)")
            .accessibilityIdentifier("map.place.save.\(index)")
        }
    }

    private func favoritesSection(_ trip: Trip) -> some View {
        let favorites = trip.favoritePlaces
        return Group {
            if !favorites.isEmpty {
                CardShell(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(
                            title: "Избранное",
                            subtitle: "Сохранённые места доступны без интернета и поиска",
                            icon: "star.fill"
                        )
                        ForEach(Array(favorites.indices), id: \.self) { index in
                            let place = favorites[index]
                            Button {
                                detailPlace = place
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    IconBadge(systemName: place.category.icon, tint: place.category.tint, size: 38)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(place.name)
                                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Text(place.address)
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("map.favorite.\(index)")
                            if index < favorites.count - 1 {
                                HairlineDivider()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Route scheme

    private func routeStations(for trip: Trip) -> [Station] {
        var seen = Set<String>()
        var result: [Station] = []
        func append(_ id: String) {
            guard seen.insert(id).inserted, let station = appState.station(id: id), station.hasValidCoordinate else { return }
            result.append(station)
        }
        append(trip.originStationID)
        if let route = trip.selectedRoute {
            for segment in route.allSegments {
                append(segment.fromStationID)
                append(segment.toStationID)
            }
        } else {
            append(trip.destinationStationID)
        }
        append(trip.destinationStationID)
        return result
    }

    private func routeSchemeCard(_ trip: Trip) -> some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Нитка маршрута",
                    subtitle: "Станции и плечи выбранного маршрута. Пунктирная линия соединяет станции по прямой — это схема, а не трек железнодорожных путей.",
                    icon: "point.topleft.down.to.point.bottomright.curvepath.fill"
                )
                if let route = trip.selectedRoute {
                    ForEach(Array(route.outbound.indices), id: \.self) { index in
                        let segment = route.outbound[index]
                        schemeRow(segment: segment, direction: "Туда", tint: Theme.accent)
                        if index < route.outbound.count - 1 { HairlineDivider() }
                    }
                    HairlineDivider()
                    ForEach(Array(route.inbound.indices), id: \.self) { index in
                        let segment = route.inbound[index]
                        schemeRow(segment: segment, direction: "Обратно", tint: Theme.violet)
                        if index < route.inbound.count - 1 { HairlineDivider() }
                    }
                    if let highlightedStationID, let station = appState.station(id: highlightedStationID) {
                        NoticeBanner(
                            text: "На карте подсвечена станция «\(station.name)». \(station.id == trip.destinationStationID ? "Это вокзал города назначения." : "")",
                            icon: "mappin.and.ellipse",
                            tint: Theme.warning
                        )
                    }
                } else {
                    NoticeBanner(
                        text: "Маршрут ещё не выбран. Выберите вариант «туда и обратно» на вкладке «Маршрут», и здесь появится схема всех станций и пересадок.",
                        icon: "map",
                        tint: Theme.textSecondary
                    )
                    Button {
                        appState.selectedTab = .route
                    } label: {
                        Label("К выбору маршрута", systemImage: "arrow.right.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("map.goToRoute")
                }
            }
        }
    }

    private func schemeRow(segment: TrainSegment, direction: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: segment.trainType.icon)
                .font(.footnote.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("\(direction) · поезд №\(segment.trainNumber)")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(appState.stationName(id: segment.fromStationID)) → \(appState.stationName(id: segment.toStationID))")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Text("\(DateFormatters.time.string(from: segment.departure))–\(DateFormatters.time.string(from: segment.arrival))")
                .font(.system(.footnote, design: .rounded, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Return countdown

    private func returnCard(_ trip: Trip) -> some View {
        TimelineView(.periodic(from: .now, by: appState.settings.effectiveUITickInterval)) { context in
            let now = context.date
            let route = trip.selectedRoute
            let phase = JourneyEngine.phase(for: trip, now: now)
            let nextEvent = JourneyEngine.nextEvent(for: trip, stations: appState.allStations, phase: phase, now: now)
            let destination = appState.station(id: trip.destinationStationID)
            return CardShell(padding: 16, tint: Theme.accent.opacity(0.3)) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(
                        title: "Возвращение в город",
                        subtitle: "Обратный отсчёт до поезда домой и оценка пути до вокзала",
                        icon: "clock.badge.checkmark"
                    )
                    if let route {
                        let returnDeparture = route.returnDeparture
                        let firstInbound = route.inbound.first
                        if phase == .completed {
                            NoticeBanner(
                                text: "Поездка завершена. Обратный поезд и напоминания больше не отслеживаются.",
                                icon: "flag.checkered",
                                tint: Theme.positive
                            )
                        } else if returnDeparture > now {
                            activeReturnBlock(
                                trip: trip,
                                route: route,
                                firstInbound: firstInbound,
                                returnDeparture: returnDeparture,
                                nextEvent: nextEvent,
                                now: now
                            )
                        } else {
                            NoticeBanner(
                                text: "Обратный поезд по расписанию уже отправился. Если поездка ещё активна, отметьте события вручную на вкладке «В пути».",
                                icon: "info.circle.fill",
                                tint: Theme.warning
                            )
                        }
                        walkingEstimateBlock(trip: trip, destination: destination, returnDeparture: returnDeparture > now && phase != .completed ? returnDeparture : nil, now: now)
                    } else {
                        NoticeBanner(
                            text: "Маршрут ещё не выбран — время обратного поезда и расчёт до вокзала появятся после выбора маршрута.",
                            icon: "map",
                            tint: Theme.textSecondary
                        )
                    }
                    Text("Время в поясе Европы/Минск (UTC+3). Оценка ходьбы — по прямой при скорости 4,5 км/ч; реальный путь по улицам может быть длиннее.")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func activeReturnBlock(
        trip: Trip,
        route: RouteOption,
        firstInbound: TrainSegment?,
        returnDeparture: Date,
        nextEvent: JourneyEvent?,
        now: Date
    ) -> some View {
        let destinationName = appState.stationName(id: trip.destinationStationID)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ДО ОБРАТНОГО ПОЕЗДА")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(Theme.textTertiary)
                    Text(CountdownFormat.text(until: returnDeparture, now: now, style: .short))
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .foregroundStyle(Theme.accent)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityIdentifier("map.return.countdown")
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Отправление")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(DateFormatters.time.string(from: returnDeparture))
                        .font(.system(.title2, design: .rounded, weight: .heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                    Text(DateFormatters.dayWithWeekday.string(from: returnDeparture))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            FlowLayout(spacing: 6) {
                if let firstInbound {
                    TagPill(text: "Поезд №\(firstInbound.trainNumber) из \(destinationName)", icon: "tram.fill", tint: Theme.violet)
                }
                TagPill(text: "В городе ещё \(DurationFormat.short(minutes: max(0, RouteOption.minutes(from: now, to: returnDeparture))))", icon: "hourglass", tint: Theme.accent)
                TagPill(text: "Выходить с запасом к \(DateFormatters.time.string(from: returnDeparture.addingTimeInterval(-JourneyEngine.returnPreparationLead)))", icon: "figure.walk", tint: Theme.positive)
            }
            if let nextEvent {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: nextEvent.icon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.accent)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Ближайшее событие: \(nextEvent.title)")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(DateFormatters.dateTime.string(from: nextEvent.date)) · \(nextEvent.subtitle)")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                }
                .padding(10)
                .background(Theme.surfaceMuted.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private func walkingEstimateBlock(
        trip: Trip,
        destination: Station?,
        returnDeparture: Date?,
        now: Date
    ) -> some View {
        if let destination {
            let stationName = destination.shortName
            if appState.settings.gpsEnabled, appState.gpsState.hasFix, let location = appState.gpsState.location {
                let distance = GeoMath.distanceMeters(from: location.coordinate, to: destination.coordinate)
                let walkingMinutes = max(1, Int((distance / 75).rounded()))
                let arrival = now.addingTimeInterval(Double(walkingMinutes) * 60)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Путь до вокзала «\(stationName)»")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    FlowLayout(spacing: 6) {
                        TagPill(text: "По прямой \(GeoMath.formatDistance(distance))", icon: "location.fill", tint: Theme.accent)
                        TagPill(text: "Пешком ≈ \(DurationFormat.short(minutes: walkingMinutes))", icon: "figure.walk", tint: Theme.positive)
                        TagPill(text: "Прибытие ≈ \(DateFormatters.time.string(from: arrival))", icon: "clock.fill", tint: Theme.violet)
                    }
                    if let returnDeparture {
                        let bufferDate = returnDeparture.addingTimeInterval(-10 * 60)
                        let leavingDate = returnDeparture.addingTimeInterval(-JourneyEngine.returnPreparationLead)
                        if arrival > bufferDate {
                            NoticeBanner(
                                text: "Можно опоздать: если выйти прямо сейчас, расчётное прибытие на вокзал — около \(DateFormatters.time.string(from: arrival)), а поезд отправляется в \(DateFormatters.time.string(from: returnDeparture)). Поторопитесь или рассмотрите такси.",
                                icon: "exclamationmark.triangle.fill",
                                tint: Theme.danger
                            )
                        } else if now >= leavingDate {
                            NoticeBanner(
                                text: "Пора выходить на вокзал: по плану это нужно было сделать в \(DateFormatters.time.string(from: leavingDate)). При выходе сейчас расчётное прибытие — около \(DateFormatters.time.string(from: arrival)).",
                                icon: "clock.badge.exclamationmark.fill",
                                tint: Theme.warning
                            )
                        } else {
                            NoticeBanner(
                                text: "Если выйти в \(DateFormatters.time.string(from: leavingDate)), расчётное прибытие на вокзал — около \(DateFormatters.time.string(from: arrival)), это раньше, чем за 10 минут до отправления (\(DateFormatters.time.string(from: bufferDate))).",
                                icon: "checkmark.circle.fill",
                                tint: Theme.positive
                            )
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceMuted.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityIdentifier("map.return.walk")
            } else {
                NoticeBanner(
                    text: appState.settings.gpsEnabled
                        ? "GPS пока не даёт координат (\(appState.gpsSummaryText)). Расстояние и время до вокзала «\(stationName)» не рассчитаны — откройте вкладку «В пути», чтобы разрешить геолокацию."
                        : "GPS выключен в настройках. Расстояние и время до вокзала «\(stationName)» не рассчитаны; оценка появится после включения геолокации.",
                    icon: "location.slash.fill",
                    tint: Theme.textSecondary
                )
            }
        }
    }

    // MARK: - Walk plan

    private var usingGPSForWalkStart: Bool {
        appState.settings.gpsEnabled && appState.gpsState.hasFix && appState.gpsState.location != nil
    }

    private func walkStartCoordinate(_ trip: Trip) -> CLLocationCoordinate2D? {
        if usingGPSForWalkStart, let location = appState.gpsState.location {
            return location.coordinate
        }
        return appState.station(id: trip.destinationStationID)?.coordinate
    }

    private func walkPlanCard(_ trip: Trip) -> some View {
        let stops = trip.sortedWalkPlan
        let summary = WalkPlanCalculator.summary(stops: stops, start: walkStartCoordinate(trip))
        return CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Прогулка по городу",
                    subtitle: stops.isEmpty
                        ? "Соберите список мест — план сохранится в поездке и будет доступен без сети."
                        : "Остановок: \(stops.count) · посещено \(summary.visitedCount)",
                    icon: "figure.walk"
                )

                if stops.isEmpty {
                    Text("Добавляйте места из списка ниже или из избранного. Порядок остановок можно менять, а к каждой — оставить заметку.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        StatTile(title: "По прямой", value: summary.distanceText, icon: "ruler", tint: Theme.violet)
                        StatTile(title: "Оценка ходьбы", value: summary.timeText, icon: "clock.fill", tint: Theme.positive)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Пройдено остановок")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                            Spacer(minLength: 4)
                            Text("\(summary.visitedCount) из \(stops.count)")
                                .font(.system(.caption, design: .rounded, weight: .bold))
                                .foregroundStyle(Theme.positive)
                                .monospacedDigit()
                        }
                        LinearProgressBar(
                            value: stops.isEmpty ? 0 : Double(summary.visitedCount) / Double(stops.count),
                            tint: Theme.positive,
                            height: 7
                        )
                    }
                    if walkRoutesLoading {
                        HStack(spacing: 8) {
                            ProgressView().tint(Theme.accent)
                            Text("Строим пеший маршрут по улицам через MapKit…")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                            Spacer(minLength: 0)
                        }
                    } else if let walkRoutesNote {
                        Text(walkRoutesNote)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(Array(stops.prefix(4))) { stop in
                        miniStopRow(stop: stop, number: (stops.firstIndex(where: { $0.id == stop.id }) ?? 0) + 1)
                    }
                    if stops.count > 4 {
                        Text("И ещё \(stops.count - 4) — откройте план, чтобы увидеть все остановки.")
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        showWalkPlan = true
                    } label: {
                        Label(stops.isEmpty ? "Открыть план" : "Редактировать план", systemImage: "list.number")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryAction()
                    .accessibilityIdentifier("map.walkPlan.open")

                    if !stops.isEmpty {
                        Button {
                            walkRoutesNonce += 1
                        } label: {
                            Label("Перестроить", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .secondaryAction()
                        .accessibilityIdentifier("map.walkPlan.rebuild")
                    }
                }

                Text(
                    usingGPSForWalkStart
                        ? "Оценка по прямой считается от вашей текущей позиции GPS до первой остановки. Маршрут по улицам MapKit строится от вокзала города назначения и может быть длиннее."
                        : "Оценка по прямой считается от вокзала города назначения при скорости 4,5 км/ч. Маршрут по улицам строит MapKit; его длина и время могут отличаться."
                )
                .font(.caption2)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func miniStopRow(stop: WalkPlanStop, number: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill((stop.isVisited ? Theme.positive : Theme.violet).opacity(0.15))
                if stop.isVisited {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(Theme.positive)
                } else {
                    Text("\(number)")
                        .font(.system(.caption, design: .rounded, weight: .heavy))
                        .foregroundStyle(Theme.violet)
                        .monospacedDigit()
                }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(stop.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(stop.isVisited ? Theme.textSecondary : Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if !stop.note.isEmpty {
                    Text(stop.note)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Walk routes

    private struct WalkRouteKey: Hashable {
        var tripID: UUID?
        var stops: [String]
        var startLat: Double
        var startLon: Double
        var nonce: Int
    }

    private var walkRouteKey: WalkRouteKey {
        let trip = appState.activeTrip
        let stops = (trip?.sortedWalkPlan ?? []).map { stop in
            "\(stop.id.uuidString)|\(String(format: "%.6f", stop.latitude))|\(String(format: "%.6f", stop.longitude))"
        }
        let start = trip.flatMap { appState.station(id: $0.destinationStationID)?.coordinate }
        return WalkRouteKey(
            tripID: trip?.id,
            stops: stops,
            startLat: start?.latitude ?? 0,
            startLon: start?.longitude ?? 0,
            nonce: walkRoutesNonce
        )
    }

    private func loadWalkRoutes(_ key: WalkRouteKey) async {
        guard key.tripID != nil, !key.stops.isEmpty else {
            walkRoutes = []
            walkFallbackLegs = []
            walkRoutesNote = nil
            walkRoutesLoading = false
            return
        }
        walkRoutesLoading = true
        walkRoutesNote = nil
        let stops = appState.activeTrip?.sortedWalkPlan ?? []
        guard stops.count == key.stops.count else { return }
        var points: [CLLocationCoordinate2D] = [CLLocationCoordinate2D(latitude: key.startLat, longitude: key.startLon)]
        points.append(contentsOf: stops.map(\.coordinate))
        let service = MapService()
        var routes: [WalkRoute] = []
        var fallbacks: [WalkFallbackLeg] = []
        var failed = 0
        for index in 0..<(points.count - 1) {
            if Task.isCancelled { return }
            let from = points[index]
            let to = points[index + 1]
            if let route = await service.walkingRoute(from: from, to: to) {
                routes.append(route)
            } else {
                failed += 1
                fallbacks.append(WalkFallbackLeg(index: index, coordinates: [from, to]))
            }
        }
        guard !Task.isCancelled else { return }
        walkRoutes = routes
        walkFallbackLegs = fallbacks
        walkRoutesLoading = false
        let legs = max(1, points.count - 1)
        if failed == 0 {
            let totalDistance = routes.reduce(0) { $0 + $1.distanceMeters }
            let totalTime = routes.reduce(0) { $0 + $1.expectedTravelTime }
            let minutes = max(1, Int((totalTime / 60).rounded()))
            walkRoutesNote = "Пеший маршрут по улицам (MapKit): \(GeoMath.formatDistance(totalDistance)) · около \(DurationFormat.short(minutes: minutes))."
        } else if failed == legs {
            walkRoutesNote = "MapKit не построил пеший маршрут по улицам (нет связи или маршрут недоступен). Показана оценка по прямой."
        } else {
            walkRoutesNote = "MapKit построил \(legs - failed) из \(legs) отрезков; для остальных показана прямая линия."
        }
    }
}

struct WalkFallbackLeg: Identifiable {
    let id: Int
    let index: Int
    let coordinates: [CLLocationCoordinate2D]

    init(index: Int, coordinates: [CLLocationCoordinate2D]) {
        self.id = index
        self.index = index
        self.coordinates = coordinates
    }
}

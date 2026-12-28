import XCTest
import Foundation
import UIKit
import CoreLocation
@testable import Punktir

final class PersistenceServiceTests: XCTestCase {
    private var tempURL: URL!
    private var service: PersistenceService!

    override func setUp() {
        super.setUp()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PunktirPersistenceTests-\(UUID().uuidString)", isDirectory: true)
        tempURL = url
        service = PersistenceService(baseURL: url)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Вспомогательное состояние

    private func makeFullState() -> PersistedState {
        let tripID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
        let giftID = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
        let expenseID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!

        var trip = makeTrip(route: makeTransferRoute(), ticketPurchased: true, phase: .preparation)
        trip.id = tripID
        trip.phaseChangedAt = TestTime.minsk("2026-12-27", 10, 0)
        trip.ticketsPurchasedAt = TestTime.minsk("2026-12-21", 11, 30)
        trip.ticketPriceOverride = 17.52
        trip.routeChangesCount = 1
        trip.expenses = [
            Expense(
                id: expenseID,
                title: "Билеты",
                amount: 17.52,
                category: .tickets,
                date: TestTime.minsk("2026-12-21", 11, 30),
                note: "Онлайн",
                source: .ticket,
                createdAt: TestTime.minsk("2026-12-21", 11, 30)
            )
        ]
        trip.gifts = [
            Gift(
                id: giftID,
                recipient: "Мама",
                title: "Шарф",
                estimatedCost: 50,
                shop: "ТЦ",
                note: "Тёплый",
                status: .bought,
                linkedExpenseID: expenseID,
                createdAt: TestTime.minsk("2026-12-22", 9, 0),
                purchasedAt: TestTime.minsk("2026-12-23", 15, 0)
            )
        ]
        trip.checklist = [
            ChecklistItem(title: "Паспорт", isDone: true, isDefault: true, sortOrder: 0, createdAt: TestTime.minsk("2026-12-20", 12, 0)),
            ChecklistItem(title: "Термос", isDone: false, isDefault: false, sortOrder: 9, createdAt: TestTime.minsk("2026-12-22", 12, 0))
        ]
        trip.diary = [
            DiaryEntry(
                title: "День первый",
                text: "Приехали",
                placeName: "Гомель",
                mood: .happy,
                date: TestTime.minsk("2026-12-29", 14, 0),
                photoFileNames: ["photo-1.jpg"],
                createdAt: TestTime.minsk("2026-12-29", 14, 5)
            )
        ]
        let place = makePlace(id: "p1", name: "Парк", category: .park, latitude: 52.43, longitude: 30.99)
        trip.favoritePlaces = [place]
        trip.walkPlan = [WalkPlanStop(place: place, note: "Прогулка", isVisited: true, sortOrder: 0)]
        trip.manual.startedAt = TestTime.minsk("2026-12-29", 6, 30)
        trip.manual.boardedOutboundAt = TestTime.minsk("2026-12-29", 8, 15)
        trip.manual.confirmedStationID = "zhlobin"
        trip.manual.confirmedStationAt = TestTime.minsk("2026-12-29", 7, 31)
        trip.updatedAt = TestTime.minsk("2026-12-29", 8, 15)
        trip.completedAt = nil

        var preferences = NotificationPreferences()
        preferences.departureSoon = false
        preferences.transferArrival = false
        preferences.returnReminderMinutes = [60, 15]

        var settings = AppSettings()
        settings.appearance = .dark
        settings.textSize = .extraLarge
        settings.animationsEnabled = false
        settings.hapticsEnabled = false
        settings.defaultOriginStationID = "svetlogorsk"
        settings.defaultDestinationStationID = "gomel"
        settings.defaultBudget = 305
        settings.minimumTransferMinutes = 35
        settings.preferredReturnHour = 19
        settings.preferredReturnMinute = 5
        settings.gpsEnabled = false
        settings.backgroundTrackingEnabled = true
        settings.lowPowerGPS = true
        settings.gpsUpdateFrequency = .thirtySeconds
        settings.gpsAccuracy = .hundredMeters
        settings.liveActivitiesEnabled = false
        settings.liveActivityAutoStart = false
        settings.liveActivityEndBehavior = .immediate
        settings.mapLayer = .hybrid
        settings.mapBuildings3D = false
        settings.mapEnabledCategories = [.cafe, .park]
        settings.navigatorApp = .google
        settings.onlineRefreshEnabled = false
        settings.refreshIntervalMinutes = 60
        settings.cacheOnly = true
        settings.notificationsEnabled = false
        settings.notifications = preferences

        var state = PersistedState()
        state.schemaVersion = 1
        state.trips = [trip]
        state.activeTripID = tripID
        state.settings = settings
        state.schedule = makeSnapshot(
            segments: makeFullSearchSnapshot().segments,
            status: .cached,
            method: .web,
            fetchedAt: TestTime.minsk("2026-12-28", 9, 0)
        )
        state.customStations = [
            makeStation(id: "custom-bobruisk", shortName: "Бобруйск", expressCode: "2100120", latitude: 53.15, longitude: 29.22, isCustom: true)
        ]
        state.updateHistory = [
            ScheduleUpdateRecord(
                id: UUID(uuidString: "00000000-0000-0000-0000-0000000000D4")!,
                date: TestTime.minsk("2026-12-28", 11, 0),
                status: .cached,
                method: .web,
                attemptedPairs: 3,
                succeededPairs: 2,
                failedPairs: 1,
                priceChanges: [
                    PriceChange(segmentID: "seg-1", trainNumber: "642", routeDescription: "svetlogorsk → gomel", oldPrice: 8.42, newPrice: 9.00)
                ],
                scheduleChangedSegments: 2,
                message: "Частичное обновление"
            )
        ]
        state.onboardingCompleted = true
        return state
    }

    // MARK: - Структура хранилища

    func testInitCreatesStorageLayout() {
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempURL.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
        XCTAssertEqual(service.baseURL.standardizedFileURL.path, tempURL.standardizedFileURL.path)
        XCTAssertEqual(service.stateURL.lastPathComponent, "state.json")
        XCTAssertEqual(service.stateURL.deletingLastPathComponent().standardizedFileURL.path, tempURL.standardizedFileURL.path)
        XCTAssertEqual(service.photosDirectory.lastPathComponent, "Photos")
        XCTAssertEqual(service.photosDirectory.deletingLastPathComponent().standardizedFileURL.path, tempURL.standardizedFileURL.path)
        isDirectory = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.photosDirectory.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
        XCTAssertFalse(FileManager.default.fileExists(atPath: service.stateURL.path), "state.json появляется только после сохранения")
    }

    func testLoadWithoutStateFileReturnsEmptyState() throws {
        let state = try service.load()
        XCTAssertEqual(state.schemaVersion, 1)
        XCTAssertTrue(state.trips.isEmpty)
        XCTAssertNil(state.activeTripID)
        XCTAssertEqual(state.settings, AppSettings())
        XCTAssertNil(state.schedule)
        XCTAssertTrue(state.customStations.isEmpty)
        XCTAssertTrue(state.updateHistory.isEmpty)
        XCTAssertFalse(state.onboardingCompleted)
    }

    // MARK: - Сохранение и чтение

    func testSaveAndLoadRoundTripKeepsAllEntities() throws {
        let state = makeFullState()
        try service.save(state)

        let loaded = try service.load()
        XCTAssertEqual(loaded.schemaVersion, 1)
        XCTAssertEqual(loaded.trips, state.trips, "Все поля поездки, включая маршрут, расходы, подарки, дневник и ручные отметки")
        XCTAssertEqual(loaded.trips.first?.selectedRoute, state.trips.first?.selectedRoute)
        XCTAssertEqual(loaded.trips.first?.selectedRoute?.outbound.map(\.trainNumber), ["642", "604"])
        XCTAssertEqual(loaded.trips.first?.manual.confirmedStationID, "zhlobin")
        XCTAssertEqual(loaded.activeTripID, state.activeTripID)
        XCTAssertEqual(loaded.settings, state.settings)
        XCTAssertEqual(loaded.settings.notifications.returnReminderMinutes, [60, 15])
        XCTAssertEqual(loaded.settings.mapEnabledCategories, [.cafe, .park])
        XCTAssertEqual(loaded.schedule, state.schedule)
        XCTAssertEqual(loaded.schedule?.status, .cached)
        XCTAssertEqual(loaded.customStations, state.customStations)
        XCTAssertEqual(loaded.updateHistory, state.updateHistory)
        XCTAssertTrue(loaded.onboardingCompleted)
    }

    func testSaveOverwritesPreviousState() throws {
        var state = makeFullState()
        try service.save(state)
        state.onboardingCompleted = false
        state.trips[0].title = "Новое название"
        try service.save(state)

        let loaded = try service.load()
        XCTAssertFalse(loaded.onboardingCompleted)
        XCTAssertEqual(loaded.trips.first?.title, "Новое название")
        XCTAssertEqual(loaded.trips.count, 1)

        // В каталоге остаётся только актуальный state.json — временных файлов не видно.
        let files = try FileManager.default.contentsOfDirectory(atPath: service.baseURL.path)
        XCTAssertEqual(files.filter { $0.hasPrefix("state") && $0.hasSuffix(".json") }, ["state.json"])
    }

    func testSavedJSONUsesISO8601WithoutFractionalSeconds() throws {
        try service.save(makeFullState())
        let text = String(decoding: try Data(contentsOf: service.stateURL), as: UTF8.self)

        // 06:45 по Минску (UTC+3) = 03:45 UTC.
        XCTAssertTrue(text.contains("\"2026-12-29T03:45:00Z\""), "Даты пишутся в ISO 8601 без долей секунды")
        // 18:40 по Минску = 15:40 UTC.
        XCTAssertTrue(text.contains("\"2026-12-30T15:40:00Z\""))
        XCTAssertNil(
            text.range(of: #"2026-12-29T03:45:00\.\d+Z"#, options: .regularExpression),
            "Доли секунды не попадают в сохранённый JSON"
        )
        XCTAssertTrue(text.contains("Бобруйск"), "Пользовательские станции сохраняются в том же файле")
    }

    func testLoadFillsDefaultsForMinimalDocument() throws {
        try Data("{}".utf8).write(to: service.stateURL)
        let bare = try service.load()
        XCTAssertEqual(bare.schemaVersion, 1)
        XCTAssertTrue(bare.trips.isEmpty)
        XCTAssertNil(bare.activeTripID)
        XCTAssertEqual(bare.settings, AppSettings())
        XCTAssertNil(bare.schedule)
        XCTAssertTrue(bare.customStations.isEmpty)
        XCTAssertTrue(bare.updateHistory.isEmpty)
        XCTAssertFalse(bare.onboardingCompleted)

        try Data(#"{"schemaVersion":1,"onboardingCompleted":true}"#.utf8).write(to: service.stateURL)
        let minimal = try service.load()
        XCTAssertEqual(minimal.schemaVersion, 1)
        XCTAssertTrue(minimal.trips.isEmpty)
        XCTAssertTrue(minimal.onboardingCompleted)
        XCTAssertEqual(minimal.settings, AppSettings())
    }

    // MARK: - Совместимость настроек и режим экономии

    func testLegacySettingsWithoutBatterySaverDecodeWithDefaults() throws {
        let legacy = #"""
        {
          "schemaVersion": 1,
          "trips": [],
          "settings": {
            "appearance": "dark",
            "gpsEnabled": false,
            "refreshIntervalMinutes": 60,
            "hapticsEnabled": false
          },
          "onboardingCompleted": true
        }
        """#
        try Data(legacy.utf8).write(to: service.stateURL)

        let loaded = try service.load()
        XCTAssertEqual(loaded.settings.appearance, .dark)
        XCTAssertFalse(loaded.settings.gpsEnabled)
        XCTAssertEqual(loaded.settings.refreshIntervalMinutes, 60)
        XCTAssertFalse(loaded.settings.hapticsEnabled)
        XCTAssertFalse(loaded.settings.batterySaverEnabled, "Старый state.json без нового поля загружается с выключенным режимом")
        XCTAssertEqual(loaded.settings.gpsUpdateFrequency, .fifteenSeconds)
        XCTAssertEqual(loaded.settings.notifications, NotificationPreferences())
        XCTAssertTrue(loaded.onboardingCompleted)
    }

    func testBatterySaverTightensGPSAndBackgroundIntervals() {
        var settings = AppSettings()
        settings.gpsUpdateFrequency = .fiveSeconds
        settings.gpsAccuracy = .best
        settings.backgroundTrackingEnabled = true
        settings.refreshIntervalMinutes = 10
        XCTAssertEqual(settings.effectiveGPSAccuracy, kCLLocationAccuracyBest)
        XCTAssertEqual(settings.effectiveDistanceFilter, 25)
        XCTAssertTrue(settings.effectiveBackgroundTrackingEnabled)
        XCTAssertEqual(settings.effectiveUITickInterval, 1)
        XCTAssertEqual(settings.effectivePhaseWatcherInterval, 15)

        settings.batterySaverEnabled = true
        XCTAssertEqual(settings.effectiveGPSAccuracy, kCLLocationAccuracyNearestTenMeters)
        XCTAssertEqual(settings.effectiveDistanceFilter, 200)
        XCTAssertFalse(settings.effectiveBackgroundTrackingEnabled, "Фоновое отслеживание приостанавливается")
        XCTAssertTrue(settings.effectivePausesLocationUpdatesAutomatically)
        XCTAssertEqual(settings.effectiveSignalWatchInterval, 15)
        XCTAssertEqual(settings.effectiveUITickInterval, 5)
        XCTAssertEqual(settings.effectivePhaseWatcherInterval, 60)
        XCTAssertEqual(settings.effectiveLiveActivityResyncInterval, 1800)
        XCTAssertEqual(settings.effectiveRefreshIntervalMinutes, 60)

        settings.refreshIntervalMinutes = 120
        XCTAssertEqual(settings.effectiveRefreshIntervalMinutes, 240)
        settings.gpsAccuracy = .hundredMeters
        XCTAssertEqual(settings.effectiveGPSAccuracy, kCLLocationAccuracyHundredMeters)
    }

    // MARK: - Ошибки чтения

    func testLoadCorruptFileThrowsAndKeepsDiagnosticCopy() throws {
        let corrupt = Data("{ это не JSON".utf8)
        try corrupt.write(to: service.stateURL)

        XCTAssertThrowsError(try service.load()) { error in
            guard let persistenceError = error as? PersistenceError else {
                return XCTFail("Ожидалась PersistenceError, получено: \(error)")
            }
            guard case .unreadableState(let detail) = persistenceError else {
                return XCTFail("Ожидалась ошибка unreadableState, получено: \(persistenceError)")
            }
            XCTAssertFalse(detail.isEmpty)
        }

        // Исходный файл не удалён безвозвратно.
        XCTAssertEqual(try Data(contentsOf: service.stateURL), corrupt)
        // Рядом сохранена копия для диагностики.
        let files = try FileManager.default.contentsOfDirectory(atPath: service.baseURL.path)
        let copies = files.filter { $0.hasPrefix("state.corrupt-") && $0.hasSuffix(".json") }
        XCTAssertEqual(copies.count, 1)
        let copyName = try XCTUnwrap(copies.first)
        let copyURL = service.baseURL.appendingPathComponent(copyName)
        XCTAssertEqual(try Data(contentsOf: copyURL), corrupt)
    }

    func testLoadRejectsNewerSchemaVersion() throws {
        let newer = Data(#"{"schemaVersion":2,"trips":[]}"#.utf8)
        try newer.write(to: service.stateURL)

        XCTAssertThrowsError(try service.load()) { error in
            guard let persistenceError = error as? PersistenceError else {
                return XCTFail("Ожидалась PersistenceError, получено: \(error)")
            }
            guard case .unsupportedSchema(let version) = persistenceError else {
                return XCTFail("Ожидалась ошибка unsupportedSchema, получено: \(persistenceError)")
            }
            XCTAssertEqual(version, 2)
        }

        // Файл более новой версии не считается повреждённым и не копируется.
        XCTAssertEqual(try Data(contentsOf: service.stateURL), newer)
        let files = try FileManager.default.contentsOfDirectory(atPath: service.baseURL.path)
        XCTAssertTrue(files.filter { $0.hasPrefix("state.corrupt-") }.isEmpty)
    }

    func testPersistenceErrorDescriptions() {
        XCTAssertEqual(
            PersistenceError.unreadableState("битый файл").errorDescription,
            "Не удалось прочитать сохранённые данные: битый файл"
        )
        XCTAssertEqual(
            PersistenceError.unsupportedSchema(3).errorDescription,
            "Файл создан более новой версией приложения (схема 3)."
        )
        XCTAssertEqual(
            PersistenceError.invalidBackup("нет полей").errorDescription,
            "Некорректная резервная копия: нет полей"
        )
    }

    // MARK: - Фотографии дневника

    func testSavePhotoRecodesImageToJPEGAndFallsBackToRawData() throws {
        let tripID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!

        // 1. Настоящее изображение перекодируется в JPEG.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8), format: format)
        let image = renderer.image { context in
            context.cgContext.setFillColor(UIColor.systemBlue.cgColor)
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let png = try XCTUnwrap(image.pngData())
        let jpegName = try service.savePhoto(png, tripID: tripID)

        XCTAssertTrue(jpegName.hasPrefix("\(tripID.uuidString)-"))
        XCTAssertTrue(jpegName.hasSuffix(".jpg"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.photoURL(jpegName).path))
        let jpegData = try Data(contentsOf: service.photoURL(jpegName))
        XCTAssertNotEqual(jpegData, png, "Исходный PNG не записывается как есть")
        XCTAssertEqual(Array(jpegData.prefix(2)), [0xFF, 0xD8], "Сигнатура JPEG")
        let loaded = try XCTUnwrap(service.loadPhoto(named: jpegName))
        XCTAssertEqual(loaded.size.width, 8, accuracy: 0.01)
        XCTAssertEqual(loaded.size.height, 8, accuracy: 0.01)

        // 2. Байты, которые не декодируются как изображение, сохраняются без изменений.
        let raw = Data([0x00, 0x01, 0x02, 0xFE, 0xFF])
        let rawName = try service.savePhoto(raw, tripID: tripID)
        XCTAssertTrue(rawName.hasPrefix("\(tripID.uuidString)-"))
        XCTAssertTrue(rawName.hasSuffix(".jpg"))
        XCTAssertNotEqual(rawName, jpegName)
        XCTAssertEqual(try Data(contentsOf: service.photoURL(rawName)), raw)
        XCTAssertNil(service.loadPhoto(named: rawName))

        // 3. Имена файлов уникальны даже для одинаковых данных.
        let duplicateName = try service.savePhoto(raw, tripID: tripID)
        XCTAssertNotEqual(duplicateName, rawName)
        XCTAssertNotEqual(duplicateName, jpegName)
        XCTAssertEqual(Set([jpegName, rawName, duplicateName]).count, 3)
    }

    func testDeletePhotoDeletePhotosAndRemoveAll() throws {
        let tripID = UUID()
        let first = try service.savePhoto(Data([1, 2, 3]), tripID: tripID)
        let second = try service.savePhoto(Data([4, 5, 6]), tripID: tripID)
        let third = try service.savePhoto(Data([7, 8, 9]), tripID: tripID)

        service.deletePhoto(named: first)
        XCTAssertFalse(FileManager.default.fileExists(atPath: service.photoURL(first).path))
        XCTAssertNil(service.loadPhoto(named: first))
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.photoURL(second).path))

        // Удаление несуществующего файла безопасно и не трогает остальные.
        service.deletePhoto(named: first)
        service.deletePhoto(named: "нет-такого-файла.jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.photoURL(third).path))

        service.deletePhotos(named: [second, third])
        XCTAssertFalse(FileManager.default.fileExists(atPath: service.photoURL(second).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: service.photoURL(third).path))

        try service.save(makeFullState())
        let remaining = try service.savePhoto(Data([1]), tripID: tripID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.photoURL(remaining).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.stateURL.path))

        service.removeAll()

        XCTAssertFalse(FileManager.default.fileExists(atPath: service.stateURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: service.photoURL(remaining).path))
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.photosDirectory.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue, "Папка фотографий создаётся заново")
        let loaded = try service.load()
        XCTAssertTrue(loaded.trips.isEmpty)
        XCTAssertFalse(loaded.onboardingCompleted)

        // Повторный вызов на пустом хранилище безопасен.
        service.removeAll()
        XCTAssertTrue(FileManager.default.fileExists(atPath: service.photosDirectory.path))
    }
}

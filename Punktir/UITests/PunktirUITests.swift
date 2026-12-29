import XCTest

/// Дымовой UI-тест: запускает приложение в изолированном режиме `-uiTesting`
/// (временное хранилище, онбординг пропущен, создаётся одна поездка по умолчанию),
/// проверяет наличие всех четырёх вкладок, открывает «Компаньон» и настройки.
/// Тест намеренно не зависит от сети и не проверяет живые данные pass.rw.by.
@MainActor
final class PunktirUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        return app
    }

    func testMainTabsAndSettingsSmoke() throws {
        let app = launchApp()

        // Главный экран с панелью вкладок появляется после загрузки состояния.
        let companionTab = app.tabBars.buttons["Компаньон"]
        XCTAssertTrue(companionTab.waitForExistence(timeout: 30), "Панель вкладок должна появиться после запуска")

        for title in ["Маршрут", "В пути", "Карта", "Компаньон"] {
            XCTAssertTrue(app.tabBars.buttons[title].exists, "Ожидалась вкладка \(title)")
        }

        capture(app, name: "01-route")

        // Переходим на вкладку «Компаньон».
        companionTab.tap()
        let tripTitle = app.staticTexts["companion.tripTitle"]
        XCTAssertTrue(
            tripTitle.waitForExistence(timeout: 15),
            "На вкладке «Компаньон» должна показаться активная поездка (создаётся по умолчанию в режиме -uiTesting)"
        )
        capture(app, name: "02-companion")

        // Открываем настройки.
        let settingsButton = app.buttons["companion.openSettings"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10), "Кнопка настроек должна быть доступна")
        settingsButton.tap()

        let done = app.buttons["settings.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15), "Лист настроек должен открыться")
        done.tap()

        // После закрытия настроек снова виден «Компаньон».
        XCTAssertTrue(tripTitle.waitForExistence(timeout: 15), "После закрытия настроек должен снова открыться «Компаньон»")
        XCTAssertFalse(done.exists, "Лист настроек должен быть закрыт")
    }

    func testTripEditorShowsStationsAndSameDayWithoutMandatoryBudget() {
        let app = launchApp()
        let edit = app.buttons["route.editTrip"]
        XCTAssertTrue(edit.waitForExistence(timeout: 30))
        edit.tap()
        let save = app.buttons["tripEditor.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertTrue(app.switches["Обратно в тот же день"].exists)
        XCTAssertFalse(app.textFields["Общий бюджет поездки"].exists)
        capture(app, name: "03-trip-editor")
        save.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testFreshInstallDoesNotOfferUnverifiedLegacyTrains() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["route.refresh"].waitForExistence(timeout: 30))
        let legacyOptions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "route.option."))
        XCTAssertEqual(legacyOptions.count, 0)
        XCTAssertTrue(app.staticTexts["Пока нет подходящих вариантов"].exists)
    }
}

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
        let companionTab = app.buttons["tab.companion"]
        XCTAssertTrue(companionTab.waitForExistence(timeout: 30), "Панель вкладок должна появиться после запуска")

        for identifier in ["tab.route", "tab.journey", "tab.map", "tab.companion"] {
            XCTAssertTrue(app.buttons[identifier].exists, "Ожидалась вкладка \(identifier)")
        }

        // Переходим на вкладку «Компаньон».
        companionTab.tap()
        let tripTitle = app.staticTexts["companion.tripTitle"]
        XCTAssertTrue(
            tripTitle.waitForExistence(timeout: 15),
            "На вкладке «Компаньон» должна показаться активная поездка (создаётся по умолчанию в режиме -uiTesting)"
        )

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
}

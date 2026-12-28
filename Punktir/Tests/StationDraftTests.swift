import XCTest
@testable import Punktir

final class StationDraftTests: XCTestCase {
    private func makeValidDraft() -> StationDraft {
        var draft = StationDraft()
        draft.name = "Бобруйск"
        draft.expressCode = "2100120"
        draft.latitudeText = "53.15"
        draft.longitudeText = "29.22"
        return draft
    }

    private func assertFailure(
        _ draft: StationDraft,
        _ expected: StationValidationError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch draft.validate() {
        case .success(let value):
            XCTFail("Ожидалась ошибка \(expected), получено: \(value)", file: file, line: line)
        case .failure(let error):
            XCTAssertEqual(error, expected, file: file, line: line)
        }
    }

    // MARK: - Успешная проверка

    func testValidateTrimsAndNormalizesFields() {
        var draft = StationDraft()
        draft.name = "  Бобруйск  "
        draft.shortName = "   "
        draft.city = "   "
        draft.expressCode = " 2100120 "
        draft.esrCode = "   "
        draft.latitudeText = " 53,15 "
        draft.longitudeText = " 29.22 "

        switch draft.validate() {
        case .success(let validated):
            XCTAssertEqual(validated.name, "Бобруйск")
            XCTAssertEqual(validated.shortName, "Бобруйск", "Пустое сокращение заменяется названием")
            XCTAssertEqual(validated.city, "Бобруйск", "Пустой город заменяется названием")
            XCTAssertEqual(validated.expressCode, "2100120")
            XCTAssertNil(validated.esrCode, "Пустой ESR не сохраняется")
            XCTAssertEqual(validated.latitude, 53.15, accuracy: 1e-9)
            XCTAssertEqual(validated.longitude, 29.22, accuracy: 1e-9)
        case .failure(let error):
            XCTFail("Ожидался успех, получено: \(error)")
        }
    }

    func testValidateKeepsExplicitShortNameCityAndEsr() {
        var draft = makeValidDraft()
        draft.name = "  Светлогорск-на-Березине "
        draft.shortName = " Светлогорск "
        draft.city = " Светлогорск "
        draft.expressCode = " 2100217 "
        draft.esrCode = " 150012 "
        draft.latitudeText = "-0,5"
        draft.longitudeText = "-180"

        switch draft.validate() {
        case .success(let validated):
            XCTAssertEqual(validated.name, "Светлогорск-на-Березине")
            XCTAssertEqual(validated.shortName, "Светлогорск")
            XCTAssertEqual(validated.city, "Светлогорск")
            XCTAssertEqual(validated.expressCode, "2100217")
            XCTAssertEqual(validated.esrCode, "150012")
            XCTAssertEqual(validated.latitude, -0.5, accuracy: 1e-9)
            XCTAssertEqual(validated.longitude, -180, accuracy: 1e-9)
        case .failure(let error):
            XCTFail("Ожидался успех, получено: \(error)")
        }
    }

    func testCityFallsBackToShortNameWhenNameDiffers() {
        var draft = makeValidDraft()
        draft.name = "Станция Бобруйск"
        draft.shortName = " Бобруйск "
        draft.city = ""

        guard case .success(let validated) = draft.validate() else {
            return XCTFail("Ожидался успех")
        }
        XCTAssertEqual(validated.city, "Бобруйск", "Без города берётся сокращённое название, а не полное")
    }

    func testCoordinateAndCodeBoundariesAreAccepted() {
        let coordinateCases: [(lat: String, lon: String, latValue: Double, lonValue: Double)] = [
            ("90", "180", 90, 180),
            ("-90", "-180", -90, -180),
            ("0", "0", 0, 0),
            ("52,4306959", "30,9907826", 52.4306959, 30.9907826)
        ]
        for item in coordinateCases {
            var draft = makeValidDraft()
            draft.latitudeText = item.lat
            draft.longitudeText = item.lon
            switch draft.validate() {
            case .success(let validated):
                XCTAssertEqual(validated.latitude, item.latValue, accuracy: 1e-9, "Широта \(item.lat)")
                XCTAssertEqual(validated.longitude, item.lonValue, accuracy: 1e-9, "Долгота \(item.lon)")
            case .failure(let error):
                XCTFail("Координаты \(item.lat), \(item.lon) должны приниматься, получено: \(error)")
            }
        }

        // Границы длины экспресс-кода: 4 и 12 цифр допустимы.
        for code in ["1234", "2100120", "123456789012"] {
            var draft = makeValidDraft()
            draft.expressCode = code
            guard case .success(let validated) = draft.validate() else {
                return XCTFail("Код \(code) должен приниматься")
            }
            XCTAssertEqual(validated.expressCode, code)
        }
    }

    // MARK: - Ошибки

    func testEmptyNameIsRejected() {
        var draft = makeValidDraft()
        draft.name = "   \n "
        assertFailure(draft, .emptyName)

        draft.name = ""
        assertFailure(draft, .emptyName)
    }

    func testInvalidExpressCodeIsRejected() {
        let invalidCodes = ["", "123", "1234567890123", "21001a0", "2100 120", "2100-120", "2100.120"]
        for code in invalidCodes {
            var draft = makeValidDraft()
            draft.expressCode = code
            assertFailure(draft, .invalidExpressCode)
        }
    }

    func testInvalidLatitudeIsRejected() {
        let invalidLatitudes = ["", "   ", "abc", "53.15.2", "90.0001", "-90.1", "91", "nan", "inf", "-inf", "53,1,5"]
        for latitude in invalidLatitudes {
            var draft = makeValidDraft()
            draft.latitudeText = latitude
            assertFailure(draft, .invalidLatitude)
        }
    }

    func testInvalidLongitudeIsRejected() {
        let invalidLongitudes = ["", "   ", "abc", "29.22.1", "180.1", "-181", "200", "nan", "-inf", "29,2,2"]
        for longitude in invalidLongitudes {
            var draft = makeValidDraft()
            draft.longitudeText = longitude
            assertFailure(draft, .invalidLongitude)
        }
    }

    func testValidationReportsFirstProblemInFormOrder() {
        // Пустой черновик: сначала проверяется название.
        assertFailure(StationDraft(), .emptyName)

        // Название есть, код неверный — сообщаем о коде, даже если координаты тоже неверны.
        var draft = StationDraft()
        draft.name = "Бобруйск"
        assertFailure(draft, .invalidExpressCode)

        // Код верный, широта неверная — сообщаем о широте, даже если долгота тоже неверна.
        draft.expressCode = "2100120"
        assertFailure(draft, .invalidLatitude)

        // Широта верная, долгота неверная.
        draft.latitudeText = "53.15"
        assertFailure(draft, .invalidLongitude)

        // Осталось заполнить только долготу.
        draft.longitudeText = "29.22"
        guard case .success(let validated) = draft.validate() else {
            return XCTFail("Полный черновик должен проходить проверку")
        }
        XCTAssertEqual(validated.name, "Бобруйск")
        XCTAssertEqual(validated.city, "Бобруйск")
    }

    func testValidationErrorMessages() {
        XCTAssertEqual(StationValidationError.emptyName.errorDescription, "Укажите название станции.")
        XCTAssertEqual(
            StationValidationError.invalidExpressCode.errorDescription,
            "Экспресс-код должен состоять из 4–12 цифр (например, 2100100)."
        )
        XCTAssertEqual(
            StationValidationError.invalidLatitude.errorDescription,
            "Широта должна быть числом от −90 до 90."
        )
        XCTAssertEqual(
            StationValidationError.invalidLongitude.errorDescription,
            "Долгота должна быть числом от −180 до 180."
        )
    }

    // MARK: - Черновик из существующей станции

    func testInitFromStationAndRoundTripValidation() throws {
        let station = Station(
            id: "svetlogorsk",
            name: "Светлогорск",
            shortName: "Светлогорск",
            expressCode: "2100217",
            esrCode: "150012",
            latitude: 52.630939,
            longitude: 29.7149888,
            city: "Светлогорск",
            isCustom: true
        )
        let draft = StationDraft(station: station)
        XCTAssertEqual(draft.name, "Светлогорск")
        XCTAssertEqual(draft.shortName, "", "Сокращение, совпадающее с названием, не дублируется")
        XCTAssertEqual(draft.city, "Светлогорск")
        XCTAssertEqual(draft.expressCode, "2100217")
        XCTAssertEqual(draft.esrCode, "150012")
        XCTAssertEqual(draft.latitudeText, String(format: "%.6f", 52.630939))
        XCTAssertEqual(draft.longitudeText, String(format: "%.6f", 29.7149888))

        guard case .success(let validated) = draft.validate() else {
            return XCTFail("Черновик существующей станции должен проходить проверку")
        }
        XCTAssertEqual(validated.name, "Светлогорск")
        XCTAssertEqual(validated.shortName, "Светлогорск")
        XCTAssertEqual(validated.city, "Светлогорск")
        XCTAssertEqual(validated.expressCode, "2100217")
        XCTAssertEqual(validated.esrCode, "150012")
        XCTAssertEqual(validated.latitude, 52.630939, accuracy: 1e-6)
        XCTAssertEqual(validated.longitude, 29.7149888, accuracy: 1e-6)

        let noEsr = makeStation(id: "custom-bobruisk", shortName: "Бобруйск", expressCode: "2100120", latitude: 53.15, longitude: 29.22, isCustom: true)
        let noEsrDraft = StationDraft(station: noEsr)
        XCTAssertEqual(noEsrDraft.shortName, "")
        XCTAssertEqual(noEsrDraft.esrCode, "")
        XCTAssertEqual(noEsrDraft.city, "Бобруйск")
        XCTAssertEqual(noEsrDraft.latitudeText, "53.150000")
        XCTAssertEqual(noEsrDraft.longitudeText, "29.220000")

        guard case .success(let validatedNoEsr) = noEsrDraft.validate() else {
            return XCTFail("Черновик без ESR должен проходить проверку")
        }
        XCTAssertNil(validatedNoEsr.esrCode)
        XCTAssertEqual(validatedNoEsr.shortName, "Бобруйск")
        XCTAssertEqual(validatedNoEsr.city, "Бобруйск")
        XCTAssertEqual(validatedNoEsr.latitude, 53.15, accuracy: 1e-9)
        XCTAssertEqual(validatedNoEsr.longitude, 29.22, accuracy: 1e-9)
    }
}

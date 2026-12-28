import Foundation

enum StationValidationError: LocalizedError, Equatable {
    case emptyName
    case invalidExpressCode
    case invalidLatitude
    case invalidLongitude

    var errorDescription: String? {
        switch self {
        case .emptyName: return "Укажите название станции."
        case .invalidExpressCode: return "Экспресс-код должен состоять из 4–12 цифр (например, 2100100)."
        case .invalidLatitude: return "Широта должна быть числом от −90 до 90."
        case .invalidLongitude: return "Долгота должна быть числом от −180 до 180."
        }
    }
}

struct ValidatedStationDraft: Equatable {
    var name: String
    var shortName: String
    var city: String
    var expressCode: String
    var esrCode: String?
    var latitude: Double
    var longitude: Double
}

/// Проверяемый черновик пользовательской станции. Используется формой настроек
/// и покрывается unit-тестами.
struct StationDraft: Equatable {
    var name: String = ""
    var shortName: String = ""
    var city: String = ""
    var expressCode: String = ""
    var esrCode: String = ""
    var latitudeText: String = ""
    var longitudeText: String = ""

    init() {}

    init(station: Station) {
        name = station.name
        shortName = station.shortName == station.name ? "" : station.shortName
        city = station.city
        expressCode = station.expressCode
        esrCode = station.esrCode ?? ""
        latitudeText = String(format: "%.6f", station.latitude)
        longitudeText = String(format: "%.6f", station.longitude)
    }

    func validate() -> Result<ValidatedStationDraft, StationValidationError> {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return .failure(.emptyName) }
        let trimmedCode = expressCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedCode.count >= 4, trimmedCode.count <= 12, trimmedCode.allSatisfy(\.isNumber) else {
            return .failure(.invalidExpressCode)
        }
        let normalizedLat = latitudeText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLon = longitudeText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let latitude = Double(normalizedLat), (-90.0...90.0).contains(latitude) else {
            return .failure(.invalidLatitude)
        }
        guard let longitude = Double(normalizedLon), (-180.0...180.0).contains(longitude) else {
            return .failure(.invalidLongitude)
        }
        let trimmedShort = shortName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCity = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEsr = esrCode.trimmingCharacters(in: .whitespacesAndNewlines)
        return .success(ValidatedStationDraft(
            name: trimmedName,
            shortName: trimmedShort.isEmpty ? trimmedName : trimmedShort,
            city: trimmedCity.isEmpty ? trimmedShort.isEmpty ? trimmedName : trimmedShort : trimmedCity,
            expressCode: trimmedCode,
            esrCode: trimmedEsr.isEmpty ? nil : trimmedEsr,
            latitude: latitude,
            longitude: longitude
        ))
    }
}

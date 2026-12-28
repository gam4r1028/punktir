import Foundation

private final class BundledResourcesBundleToken: NSObject {}

/// Загрузка встроенных ресурсов: каталога станций и ручного снимка расписания.
/// Если файл ресурса отсутствует или повреждён, приложение не падает, а
/// возвращает минимальный проверенный набор и честный пустой снимок.
enum BundledResources {
    static let verifiedStations: [Station] = [
        Station(id: "svetlogorsk", name: "Светлогорск-на-Березине", shortName: "Светлогорск", expressCode: "2100217", esrCode: nil, latitude: 52.6309390, longitude: 29.7149888, city: "Светлогорск"),
        Station(id: "zhlobin", name: "Жлобин", shortName: "Жлобин", expressCode: "2100080", esrCode: nil, latitude: 52.8901755, longitude: 30.0367368, city: "Жлобин"),
        Station(id: "kalinkovichi", name: "Калинковичи", shortName: "Калинковичи", expressCode: "2100090", esrCode: nil, latitude: 52.1389775, longitude: 29.3134736, city: "Калинковичи"),
        Station(id: "gomel", name: "Гомель", shortName: "Гомель", expressCode: "2100100", esrCode: nil, latitude: 52.4306959, longitude: 30.9907826, city: "Гомель")
    ]

    static func loadStations(bundle: Bundle? = nil) -> [Station] {
        guard let url = resourceURL(named: "stations", bundle: bundle),
              let data = try? Data(contentsOf: url),
              let stations = try? JSONDecoder().decode([Station].self, from: data),
              !stations.isEmpty else {
            return verifiedStations
        }
        return stations
    }

    static func loadSnapshot(bundle: Bundle? = nil) -> ScheduleSnapshot {
        guard let url = resourceURL(named: "routes", bundle: bundle),
              let data = try? Data(contentsOf: url),
              let snapshot = try? PunktirJSON.decode(ScheduleSnapshot.self, from: data) else {
            return ScheduleSnapshot(
                status: .unavailable,
                method: .bundled,
                fetchedAt: Date(timeIntervalSince1970: 0),
                note: "Встроенный снимок расписания не найден. Обновите расписание или импортируйте снимок.",
                segments: []
            )
        }
        return snapshot
    }

    private static func resourceURL(named name: String, bundle: Bundle?) -> URL? {
        let bundles = bundle.map { [$0] } ?? (
            [Bundle(for: BundledResourcesBundleToken.self), .main] + Bundle.allBundles + Bundle.allFrameworks
        )
        for candidate in bundles {
            if let url = candidate.url(forResource: name, withExtension: "json")
                ?? candidate.url(forResource: name, withExtension: "json", subdirectory: "Resources") {
                return url
            }
        }
        return nil
    }
}

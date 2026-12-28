import Foundation
import UIKit

enum PersistenceError: LocalizedError {
    case unreadableState(String)
    case unsupportedSchema(Int)
    case invalidBackup(String)

    var errorDescription: String? {
        switch self {
        case .unreadableState(let detail): return "Не удалось прочитать сохранённые данные: \(detail)"
        case .unsupportedSchema(let version): return "Файл создан более новой версией приложения (схема \(version))."
        case .invalidBackup(let detail): return "Некорректная резервная копия: \(detail)"
        }
    }
}

/// Локальное хранилище: один атомарно записываемый JSON-файл состояния и папка
/// фотографий дневника. Никакие пользовательские данные не уходят в сеть.
final class PersistenceService {
    let baseURL: URL
    let stateURL: URL
    let photosDirectory: URL

    init(baseURL: URL? = nil) {
        let root = baseURL ?? Self.defaultBaseURL()
        self.baseURL = root
        self.stateURL = root.appendingPathComponent("state.json", isDirectory: false)
        self.photosDirectory = root.appendingPathComponent("Photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: photosDirectory, withIntermediateDirectories: true)
    }

    static func defaultBaseURL() -> URL {
        let fm = FileManager.default
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            let testRoot = fm.temporaryDirectory.appendingPathComponent("PunktirUITesting", isDirectory: true)
            // Каждый UI-запуск начинается с чистого состояния, чтобы сценарий был воспроизводимым.
            try? fm.removeItem(at: testRoot)
            try? fm.createDirectory(at: testRoot, withIntermediateDirectories: true)
            return testRoot
        }
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let root = support.appendingPathComponent("Punktir", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    func load() throws -> PersistedState {
        guard FileManager.default.fileExists(atPath: stateURL.path) else {
            return PersistedState()
        }
        do {
            let data = try Data(contentsOf: stateURL)
            let state = try PunktirJSON.decode(PersistedState.self, from: data)
            guard state.schemaVersion <= 1 else {
                throw PersistenceError.unsupportedSchema(state.schemaVersion)
            }
            return state
        } catch let error as PersistenceError {
            throw error
        } catch {
            // Повреждённый файл не удаляем безвозвратно: сохраняем рядом копию для диагностики.
            let backup = baseURL.appendingPathComponent("state.corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: stateURL, to: backup)
            throw PersistenceError.unreadableState(error.localizedDescription)
        }
    }

    func save(_ state: PersistedState) throws {
        let data = try PunktirJSON.encode(state, prettyPrinted: true)
        try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        try data.write(to: stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func savePhoto(_ data: Data, tripID: UUID) throws -> String {
        let name = "\(tripID.uuidString)-\(UUID().uuidString).jpg"
        let url = photosDirectory.appendingPathComponent(name)
        // Перекодируем в JPEG, чтобы не зависеть от формата исходника (HEIC и т. п.).
        if let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.82) {
            try jpeg.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } else {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        return name
    }

    func photoURL(_ name: String) -> URL {
        photosDirectory.appendingPathComponent(name)
    }

    func loadPhoto(named name: String) -> UIImage? {
        UIImage(contentsOfFile: photoURL(name).path)
    }

    func deletePhoto(named name: String) {
        try? FileManager.default.removeItem(at: photoURL(name))
    }

    func deletePhotos(named names: [String]) {
        names.forEach(deletePhoto(named:))
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: stateURL)
        try? FileManager.default.removeItem(at: photosDirectory)
        try? FileManager.default.createDirectory(at: photosDirectory, withIntermediateDirectories: true)
    }
}

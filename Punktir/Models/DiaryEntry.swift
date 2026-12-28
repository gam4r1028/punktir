import Foundation

enum DiaryMood: String, Codable, CaseIterable, Identifiable, Hashable {
    case inspired
    case calm
    case happy
    case tired
    case thoughtful

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inspired: return "Вдохновение"
        case .calm: return "Спокойствие"
        case .happy: return "Радость"
        case .tired: return "Усталость"
        case .thoughtful: return "Размышления"
        }
    }

    var icon: String {
        switch self {
        case .inspired: return "sparkles"
        case .calm: return "leaf.fill"
        case .happy: return "sun.max.fill"
        case .tired: return "moon.zzz.fill"
        case .thoughtful: return "thought.bubble.fill"
        }
    }
}

struct DiaryEntry: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var text: String
    var placeName: String
    var mood: DiaryMood
    var date: Date
    var photoFileNames: [String]
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        text: String,
        placeName: String = "",
        mood: DiaryMood = .calm,
        date: Date = Date(),
        photoFileNames: [String] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.text = text
        self.placeName = placeName
        self.mood = mood
        self.date = date
        self.photoFileNames = photoFileNames
        self.createdAt = createdAt
    }
}

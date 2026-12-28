import Foundation

struct ChecklistItem: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var isDone: Bool
    var isDefault: Bool
    var sortOrder: Int
    var createdAt: Date

    init(id: UUID = UUID(), title: String, isDone: Bool = false, isDefault: Bool = false, sortOrder: Int = 0, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.isDone = isDone
        self.isDefault = isDefault
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    static let defaultTitles = [
        "Паспорт", "Билеты", "Телефон", "Наушники", "Зарядное устройство",
        "Повербанк", "Вода", "Деньги", "Личные вещи"
    ]

    static func defaults() -> [ChecklistItem] {
        defaultTitles.enumerated().map { index, title in
            ChecklistItem(title: title, isDefault: true, sortOrder: index)
        }
    }
}

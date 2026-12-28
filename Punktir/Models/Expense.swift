import Foundation

enum ExpenseCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case tickets
    case gifts
    case food
    case drinks
    case transport
    case entertainment
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tickets: return "Билеты"
        case .gifts: return "Подарки"
        case .food: return "Еда"
        case .drinks: return "Напитки"
        case .transport: return "Транспорт"
        case .entertainment: return "Развлечения"
        case .other: return "Прочее"
        }
    }

    var icon: String {
        switch self {
        case .tickets: return "ticket.fill"
        case .gifts: return "gift.fill"
        case .food: return "fork.knife"
        case .drinks: return "cup.and.saucer.fill"
        case .transport: return "tram.fill"
        case .entertainment: return "sparkles"
        case .other: return "ellipsis.circle.fill"
        }
    }
}

enum ExpenseSource: String, Codable, Hashable {
    case manual
    case ticket
    case gift

    var title: String {
        switch self {
        case .manual: return "Вручную"
        case .ticket: return "Билеты по маршруту"
        case .gift: return "Из списка подарков"
        }
    }
}

struct Expense: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var amount: Double
    var category: ExpenseCategory
    var date: Date
    var note: String
    var source: ExpenseSource
    var linkedGiftID: UUID?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        amount: Double,
        category: ExpenseCategory,
        date: Date = Date(),
        note: String = "",
        source: ExpenseSource = .manual,
        linkedGiftID: UUID? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.amount = max(0, amount)
        self.category = category
        self.date = date
        self.note = note
        self.source = source
        self.linkedGiftID = linkedGiftID
        self.createdAt = createdAt
    }
}

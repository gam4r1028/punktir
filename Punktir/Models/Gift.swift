import Foundation

enum GiftStatus: String, Codable, CaseIterable, Identifiable, Hashable {
    case planned
    case needToBuy
    case bought
    case postponed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .planned: return "Запланировано"
        case .needToBuy: return "Нужно купить"
        case .bought: return "Куплено"
        case .postponed: return "Отложено"
        }
    }

    var icon: String {
        switch self {
        case .planned: return "calendar"
        case .needToBuy: return "cart.fill"
        case .bought: return "checkmark.circle.fill"
        case .postponed: return "pause.circle"
        }
    }

    var isPlannedSpend: Bool {
        self == .planned || self == .needToBuy
    }
}

struct Gift: Codable, Identifiable, Hashable {
    var id: UUID
    var recipient: String
    var title: String
    var estimatedCost: Double
    var shop: String
    var note: String
    var status: GiftStatus
    var linkedExpenseID: UUID?
    var createdAt: Date
    var purchasedAt: Date?

    init(
        id: UUID = UUID(),
        recipient: String,
        title: String,
        estimatedCost: Double,
        shop: String = "",
        note: String = "",
        status: GiftStatus = .planned,
        linkedExpenseID: UUID? = nil,
        createdAt: Date = Date(),
        purchasedAt: Date? = nil
    ) {
        self.id = id
        self.recipient = recipient
        self.title = title
        self.estimatedCost = max(0, estimatedCost)
        self.shop = shop
        self.note = note
        self.status = status
        self.linkedExpenseID = linkedExpenseID
        self.createdAt = createdAt
        self.purchasedAt = purchasedAt
    }
}

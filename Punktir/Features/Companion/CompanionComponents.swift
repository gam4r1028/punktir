import SwiftUI

/// Компактная кнопка-чип для действий внутри карточек компаньона.
struct ChipActionButton: View {
    let title: String
    var icon: String? = nil
    var tint: Color = Theme.accent
    var filled: Bool = false
    var role: ButtonRole? = nil
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption.weight(.bold))
                }
                Text(title)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(filled ? Color.white : tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(filled ? tint : tint.opacity(0.11), in: Capsule())
            .overlay(Capsule().strokeBorder(filled ? Color.clear : tint.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Пресеты бюджета для быстрого изменения суммы.
enum BudgetPresets {
    static let values: [Double] = [200, 250, 300, 350, 400, 500, 700, 1000]
}

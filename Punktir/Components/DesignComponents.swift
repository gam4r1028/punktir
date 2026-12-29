import SwiftUI

// MARK: - Liquid Glass surface

/// Единая «стеклянная» поверхность. На iOS 26 используется нативный Liquid Glass
/// (`glassEffect`), на более старых версиях — материал с полупрозрачной подложкой.
/// При включённом «Уменьшении прозрачности» материал заменяется непрозрачным цветом.
private struct GlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    let showStroke: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if reduceTransparency {
                content
                    .background(shape.fill(Theme.surfaceStrong))
                    .overlay(shape.strokeBorder(Theme.stroke, lineWidth: 1))
            } else {
                content.glassEffect(resolvedGlass(), in: shape)
            }
        } else {
            content
                .background {
                    if reduceTransparency {
                        shape.fill(Theme.surfaceStrong)
                    } else {
                        shape.fill(.ultraThinMaterial)
                            .overlay(shape.fill(Theme.surface.opacity(0.55)))
                    }
                }
                .overlay {
                    if showStroke {
                        shape.strokeBorder(Theme.stroke, lineWidth: 1)
                    }
                }
        }
    }

    @available(iOS 26.0, *)
    private func resolvedGlass() -> Glass {
        var glass: Glass = .regular
        if interactive {
            glass = glass.interactive()
        }
        if let tint {
            glass = glass.tint(tint)
        }
        return glass
    }
}

extension View {
    func glassSurface(
        cornerRadius: CGFloat = Theme.cardRadius,
        tint: Color? = nil,
        interactive: Bool = false,
        showStroke: Bool = true
    ) -> some View {
        modifier(GlassSurfaceModifier(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            tint: tint,
            interactive: interactive,
            showStroke: showStroke
        ))
    }

    func glassSurface<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false,
        showStroke: Bool = true
    ) -> some View {
        modifier(GlassSurfaceModifier(shape: shape, tint: tint, interactive: interactive, showStroke: showStroke))
    }
}

// MARK: - Buttons

struct PrimaryActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.motionSettings) private var motion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded, weight: .semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 18)
            .background {
                Capsule().fill(Theme.accentGradient)
            }
            .opacity(isEnabled ? 1 : 0.45)
            .shadow(color: Theme.accent.opacity(isEnabled ? 0.28 : 0), radius: 14, y: 6)
            .scaleEffect(configuration.isPressed && motion.animationsEnabled ? 0.97 : 1)
            .animation(motion.animationsEnabled ? .easeOut(duration: 0.16) : nil, value: configuration.isPressed)
    }
}

struct SecondaryActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.motionSettings) private var motion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded, weight: .semibold))
            .foregroundStyle(Theme.accent)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 18)
            .background {
                if reduceTransparency {
                    Capsule().fill(Theme.accentSoft)
                } else {
                    Capsule().fill(Theme.accentSoft.opacity(0.82))
                }
            }
            .overlay {
                Capsule().strokeBorder(Theme.accent.opacity(0.22), lineWidth: 1)
            }
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && motion.animationsEnabled ? 0.97 : 1)
            .animation(motion.animationsEnabled ? .easeOut(duration: 0.16) : nil, value: configuration.isPressed)
    }
}

private struct ProminentActionModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(Theme.accent)
        } else {
            content.buttonStyle(PrimaryActionButtonStyle())
        }
    }
}

private struct SecondaryActionModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(Theme.accent)
        } else {
            content.buttonStyle(SecondaryActionButtonStyle())
        }
    }
}

extension View {
    /// Основное действие экрана. На iOS 26 — `.glassProminent`, ниже — фирменная капсула.
    func prominentAction() -> some View {
        modifier(ProminentActionModifier())
    }

    /// Второстепенное действие. На iOS 26 — `.glass`, ниже — мягкая капсула.
    func secondaryAction() -> some View {
        modifier(SecondaryActionModifier())
    }
}

/// Компактная круглая кнопка без подписи. Подпись обязательна для VoiceOver.
struct CircleIconButton: View {
    let systemName: String
    let accessibilityLabel: String
    var tint: Color = Theme.accent
    var size: CGFloat = 42
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: max(15, size * 0.38), weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .glassSurface(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Chips & pills

struct FilterChip: View {
    let title: String
    var icon: String? = nil
    let isSelected: Bool
    var tint: Color = Theme.accent
    let action: () -> Void

    @Environment(\.motionSettings) private var motion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.white : Theme.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background {
                if isSelected {
                    Capsule().fill(tint)
                } else {
                    Capsule().fill(Theme.surfaceStrong.opacity(0.86))
                }
            }
            .overlay {
                Capsule().strokeBorder(isSelected ? Color.clear : Theme.stroke, lineWidth: 1)
            }
            .shadow(color: isSelected ? tint.opacity(0.24) : .clear, radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(motion.animationsEnabled ? .easeInOut(duration: 0.18) : nil, value: isSelected)
    }
}

struct TagPill: View {
    let text: String
    var icon: String? = nil
    var tint: Color = Theme.accent
    var filled: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
            }
            Text(text)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(filled ? Color.white : tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background {
            Capsule().fill(filled ? tint : tint.opacity(0.13))
        }
    }
}

struct DataStatusBadge: View {
    let status: DataStatus
    var compact: Bool = false

    var body: some View {
        TagPill(
            text: compact ? status.title : status.title,
            icon: status.icon,
            tint: status.tint,
            filled: status == .live
        )
        .accessibilityLabel("Статус данных: \(status.title). \(status.detail)")
    }
}

// MARK: - Cards & headers

struct CardShell<Content: View>: View {
    var padding: CGFloat = 18
    var cornerRadius: CGFloat = Theme.cardRadius
    var tint: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .background(Theme.surfaceStrong, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 24, height: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

struct IconBadge: View {
    let systemName: String
    var tint: Color = Theme.accent
    var size: CGFloat = 42

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: max(14, size * 0.4), weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let icon: String
    var tint: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(value)
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.surfaceStrong.opacity(0.62), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.stroke)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

struct LinearProgressBar: View {
    let value: Double
    var tint: Color = Theme.accent
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.stroke)
                Capsule()
                    .fill(tint)
                    .frame(width: max(0, min(1, value)) * proxy.size.width)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct BudgetProgressBar: View {
    let spentShare: Double
    let plannedShare: Double
    let isOverBudget: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let spent = max(0, min(1, spentShare))
            let planned = max(0, min(1 - spent, plannedShare))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.stroke)
                HStack(spacing: 0) {
                    if spent > 0 {
                        Rectangle()
                            .fill(isOverBudget ? Theme.danger : Theme.accent)
                            .frame(width: width * spent)
                    }
                    if planned > 0 {
                        Rectangle()
                            .fill(Theme.violet.opacity(0.55))
                            .frame(width: width * planned)
                    }
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

// MARK: - Empty & notice states

struct EmptyStateCard: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        CardShell {
            VStack(spacing: 12) {
                IconBadge(systemName: icon, tint: Theme.accent, size: 54)
                Text(title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .secondaryAction()
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }
}

struct NoticeBanner: View {
    let text: String
    var icon: String = "info.circle.fill"
    var tint: Color = Theme.accent
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(tint)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ToastView: View {
    let toast: ToastMessage
    let onDismiss: () -> Void
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.accent)
            Text(toast.text)
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if toast.showsExpenseUndo {
                Button("Вернуть", action: onUndo)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
            }
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Скрыть сообщение")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
        .glassSurface(cornerRadius: 20, showStroke: true)
        .shadow(color: Color.black.opacity(0.16), radius: 16, y: 6)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Formatting helpers

enum CountdownFormat {
    /// Компактный обратный отсчёт: «1 д 4 ч», «02:14:09» или «14:09».
    static func text(until date: Date, now: Date = Date()) -> String {
        let interval = date.timeIntervalSince(now)
        guard interval > 0 else { return "00:00" }
        let total = Int(interval.rounded(.down))
        let days = total / 86_400
        if days >= 1 {
            let hours = (total % 86_400) / 3_600
            return hours > 0 ? "\(days) д \(hours) ч" : "\(days) д"
        }
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    static func text(until date: Date, now: Date = Date(), style: Style) -> String {
        let interval = date.timeIntervalSince(now)
        guard interval > 0 else { return style == .long ? "сейчас" : "00:00" }
        switch style {
        case .short:
            return text(until: date, now: now)
        case .long:
            let total = Int(interval.rounded(.down))
            let days = total / 86_400
            let hours = (total % 86_400) / 3_600
            let minutes = (total % 3_600) / 60
            if days > 0 { return "\(days) д \(hours) ч \(minutes) мин" }
            if hours > 0 { return "\(hours) ч \(minutes) мин" }
            return "\(minutes) мин"
        }
    }

    enum Style {
        case short
        case long
    }
}

/// Строка «подпись — значение» для карточек деталей.
struct DetailRow: View {
    let title: String
    let value: String
    var icon: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let icon {
                Image(systemName: icon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 20)
            }
            Text(title)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Поле ввода в едином стиле приложения.
struct AppTextField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var icon: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                TextField(placeholder, text: $text)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(keyboard == .default ? .sentences : .never)
                    .autocorrectionDisabled(keyboard == .decimalPad || keyboard == .numberPad)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            }
        }
    }
}

/// Числовое поле с десятичной клавиатурой и разбором запятой/точки.
struct AppNumberField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var icon: String? = nil
    var suffix: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                TextField(placeholder, text: $text)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(Theme.textPrimary)
                    .keyboardType(.decimalPad)
                if let suffix {
                    Text(suffix)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            }
        }
    }

    static func parse(_ raw: String) -> Double? {
        let normalized = raw
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, let value = Double(normalized), value.isFinite else { return nil }
        return value
    }
}

/// Строка выбора значения в настройках и формах.
struct PickerRow<Label: View, SelectionValue: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: SelectionValue
    @ViewBuilder let label: () -> Label
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack {
            label()
            Spacer(minLength: 12)
            Picker(title, selection: $selection) {
                content()
            }
            .labelsHidden()
            .tint(Theme.accent)
        }
    }
}

/// Строка с переключателем.
struct ToggleRow: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let icon {
                IconBadge(systemName: icon, tint: Theme.accent, size: 34)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .tint(Theme.accent)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Индикатор загрузки с подписью.
struct LoadingCard: View {
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
                .tint(Theme.accent)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .glassSurface(cornerRadius: 20)
    }
}

// MARK: - Flow layout

/// Простой перенос элементов по строкам: используется для тегов, чипов
/// категорий и компактных кнопок, чтобы они не вылезали за экран при
/// крупном Dynamic Type и длинных русских подписях.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat? = nil

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = arrange(subviews: subviews, maxWidth: maxWidth)
        let gap = lineSpacing ?? spacing
        let height = rows.reduce(CGFloat.zero) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * gap
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: maxWidth.isFinite ? min(maxWidth, width) : width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews: subviews, maxWidth: bounds.width)
        let gap = lineSpacing ?? spacing
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + gap
        }
    }

    private func arrange(subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let candidateWidth = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if !current.indices.isEmpty, candidateWidth > maxWidth {
                rows.append(current)
                current = Row(indices: [index], width: size.width, height: size.height)
            } else {
                current.indices.append(index)
                current.width = candidateWidth
                current.height = max(current.height, size.height)
            }
        }
        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

import SwiftUI
import TetherCore

/// Duo's look: the violet → pink of the logo, soft cards, and the carriers' own colours. The colours live in
/// Assets.xcassets (AccentColor, DuoPink, Operator*), so dark mode has its own shade of each.
enum DuoStyle {
    /// The theme's second colour (the logo's pink in the default theme).
    static var pink: Color { DuoTheme.current.second }
    static var brand: LinearGradient {
        LinearGradient(colors: [DuoTheme.current.accent, pink], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// My message bubbles: the brand gradient, or Messages' green (Settings › Appearance).
    static var bubble: AnyShapeStyle {
        UserDefaults.standard.string(forKey: "duo.bubbles") == "classic" ? AnyShapeStyle(Color.green) : AnyShapeStyle(brand)
    }
    /// A faint wash of the brand colours behind a header.
    static var wash: LinearGradient {
        LinearGradient(colors: [DuoTheme.current.accent.opacity(0.18), pink.opacity(0.10), Color.clear],
                       startPoint: .topLeading, endPoint: .bottom)
    }

    static func color(_ op: DuoOperator) -> Color {
        switch op {
        case .mci: return Color("OperatorMCI")
        case .irancell: return Color("OperatorIrancell")
        case .rightel: return Color("OperatorRightel")
        case .shatel: return Color("OperatorShatel")
        }
    }

    static func name(_ op: DuoOperator) -> LocalizedStringKey {
        switch op {
        case .mci: return "MCI"
        case .irancell: return "Irancell"
        case .rightel: return "Rightel"
        case .shatel: return "Shatel"
        }
    }

    /// Rials with grouping in the app's digits ("۱٬۲۵۰٬۰۰۰").
    static func rials(_ v: Int64) -> String {
        v.formatted(.number.grouping(.automatic).locale(DuoDate.locale))
    }
}

/// A rounded card on the grouped background, with a hairline edge.
struct DuoCard: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
            .shadow(color: Color.black.opacity(0.06), radius: 12, y: 4)
    }
}

extension View {
    func duoCard(padding: CGFloat = 16) -> some View { modifier(DuoCard(padding: padding)) }
}

/// A capsule filter chip: filled with the brand gradient when chosen.
struct DuoChip: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var count: Int = 0
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage { Image(systemName: systemImage).font(.caption.weight(.semibold)) }
                Text(title).font(.subheadline.weight(.semibold))
                if count > 0 {
                    Text(count.formatted(.number.locale(DuoDate.locale)))
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(selected ? Color.white.opacity(0.25) : Color.accentColor.opacity(0.15), in: Capsule())
                }
            }
            .padding(.horizontal, 13).padding(.vertical, 7)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background {
                if selected { Capsule().fill(DuoStyle.brand) } else { Capsule().fill(Color(.tertiarySystemFill)) }
            }
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: selected)
    }
}

/// The carrier's round badge: its colour with the first letter of its name, or a SIM card.
struct OperatorBadge: View {
    let op: DuoOperator?
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle().fill(op.map(DuoStyle.color) ?? Color(.tertiarySystemFill))
            if let op {
                Text(op.letter).font(.system(size: size * 0.46, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            } else {
                Image(systemName: "simcard.fill").font(.system(size: size * 0.42)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension DuoOperator {
    /// The badge letter, as the carriers' own logos read in Persian.
    var letter: String {
        switch self { case .mci: return "ه"; case .irancell: return "ا"; case .rightel: return "ر"; case .shatel: return "ش" }
    }
}

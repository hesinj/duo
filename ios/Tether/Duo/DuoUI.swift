import Perception
import SwiftUI
import TetherCore
import UIKit

// MARK: - Themes

/// Duo's colour themes: two colours each (in Assets.xcassets), the brand gradient runs from the first to the second.
enum DuoTheme: String, CaseIterable, Identifiable {
    case violet, ocean, forest, sunset
    var id: String { rawValue }
    static let key = "duo.theme"

    static var current: DuoTheme {
        UserDefaults.standard.string(forKey: key).flatMap(DuoTheme.init(rawValue:)) ?? .violet
    }

    var accent: Color {
        switch self {
        case .violet: return Color("AccentColor")
        case .ocean: return Color("ThemeOceanA")
        case .forest: return Color("ThemeForestA")
        case .sunset: return Color("ThemeSunsetA")
        }
    }

    var second: Color {
        switch self {
        case .violet: return Color("DuoPink")
        case .ocean: return Color("ThemeOceanB")
        case .forest: return Color("ThemeForestB")
        case .sunset: return Color("ThemeSunsetB")
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .violet: return "Violet"
        case .ocean: return "Ocean"
        case .forest: return "Forest"
        case .sunset: return "Sunset"
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [accent, second], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Haptics

enum DuoHaptics {
    static let key = "duo.haptics"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    @MainActor static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard on else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    @MainActor static func success() {
        guard on else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Appearance settings

struct DuoAppearanceView: View {
    @AppStorage(DuoTheme.key) private var themeRaw = DuoTheme.violet.rawValue
    @AppStorage("duo.bubbles") private var bubbles = "brand"
    @AppStorage(DuoHaptics.key) private var haptics = true

    var body: some View {
        Form {
            Section("Colours") {
                HStack(spacing: 18) {
                    ForEach(DuoTheme.allCases) { t in
                        Button { themeRaw = t.rawValue; DuoHaptics.tap() } label: {
                            VStack(spacing: 6) {
                                Circle().fill(t.gradient).frame(width: 52, height: 52)
                                    .overlay(Circle().strokeBorder(Color.primary.opacity(themeRaw == t.rawValue ? 0.9 : 0), lineWidth: 3).padding(-4))
                                Text(t.title).font(.caption).foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            Section("Messages") {
                Picker("My bubbles", selection: $bubbles) {
                    Text("Brand colours").tag("brand")
                    Text("Classic green").tag("classic")
                }
                .pickerStyle(.segmented)
                HStack {
                    Spacer()
                    Text("Hello! See you at 6.").padding(.horizontal, 13).padding(.vertical, 8).foregroundStyle(.white)
                        .background(bubbles == "classic" ? AnyShapeStyle(Color.green) : AnyShapeStyle(DuoStyle.brand), in: BubbleShape(mine: true, tail: true))
                }
            }
            Section {
                Toggle("Haptic feedback", isOn: $haptics)
            }
        }
        .navigationTitle("Appearance")
    }
}

// MARK: - Call screen touches

/// Soft rings that spread from the caller's picture while the call is ringing or dialing.
struct DuoPulse: View {
    let active: Bool
    @State private var spread = false

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { i in
                Circle().strokeBorder(DuoTheme.current.second.opacity(0.5), lineWidth: 2)
                    .scaleEffect(active && spread ? 1.7 : 1)
                    .opacity(active && spread ? 0 : 0.7)
                    .animation(active ? .easeOut(duration: 1.8).repeatForever(autoreverses: false).delay(Double(i) * 0.9) : .default, value: spread)
            }
        }
        .onAppear { spread = true }
    }
}

// MARK: - Dashboard buttons on the Link tab

/// Four big buttons for what is done most: ring the phone, silence it, the week, templates.
struct DuoQuickActions: View {
    @Environment(\.appModel) private var model
    let status: StatusBody

    var body: some View {
        WithPerceptionTracking {
            HStack(spacing: 10) {
                if status.tools?.find == true {
                    tile(model.finding ? "Stop" : "Ring", model.finding ? "bell.slash.fill" : "bell.and.waves.left.and.right.fill") {
                        DuoHaptics.tap(.medium); model.setFinding(!model.finding)
                    }
                }
                if status.tools?.ringer == true {
                    let silent = status.ringer == "silent"
                    tile(silent ? "Ring on" : "Silence", silent ? "bell.fill" : "bell.slash.fill") {
                        DuoHaptics.tap(.medium); model.setRinger(silent ? "normal" : "silent")
                    }
                }
                NavigationLink { DuoStatsView() } label: { tileLabel("This week", "chart.bar.fill") }.buttonStyle(.plain)
                NavigationLink { DuoSearchView() } label: { tileLabel("Search", "magnifyingglass") }.buttonStyle(.plain)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
        }
    }

    private func tile(_ title: LocalizedStringKey, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { tileLabel(title, icon) }.buttonStyle(.plain)
    }

    private func tileLabel(_ title: LocalizedStringKey, _ icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 44, height: 44).background(DuoStyle.brand, in: Circle())
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

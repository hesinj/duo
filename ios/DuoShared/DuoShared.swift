import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Duo: what the widget and the Live Activity show of the Android phone. Written by the app (DuoLive), read by the
/// widget extension. Compiled into both targets.
struct DuoPhoneSnapshot: Codable, Equatable {
    struct Sim: Codable, Equatable, Hashable { var name: String; var signal: Int; var net: String?; var balance: String? = nil }
    var device: String
    var battery: Int
    var charging: Bool
    var linked: Bool
    var sims: [Sim]
    var updated: Date
    var unread: Int? = nil   // unread texts on this iPhone, for the lock-screen widget

    static let placeholder = DuoPhoneSnapshot(device: "Android", battery: 76, charging: false, linked: true,
                                              sims: [Sim(name: "SIM 1", signal: 3, net: "LTE")], updated: Date())
}

enum DuoShared {
    static let snapshotKey = "duo.snapshot"
    static let widgetKind = "DuoPhoneWidget"

    /// The App Group shared with the widget (Info.plist DuoAppGroup), when this install really has it: a sideloading
    /// tool may sign without App Groups, and then the widget shows "Open Duo" instead of stale or no data.
    static var group: String? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "DuoAppGroup") as? String, !g.isEmpty,
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: g) != nil else { return nil }
        return g
    }

    static var defaults: UserDefaults? { group.flatMap { UserDefaults(suiteName: $0) } }

    static func save(_ s: DuoPhoneSnapshot) {
        guard let d = defaults, let data = try? JSONEncoder().encode(s) else { return }
        d.set(data, forKey: snapshotKey)
    }

    static func load() -> DuoPhoneSnapshot? {
        guard let data = defaults?.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(DuoPhoneSnapshot.self, from: data)
    }
}

#if canImport(ActivityKit)
/// The Live Activity: the Android phone's battery and signal on the Lock Screen and in the Dynamic Island.
@available(iOS 16.1, *)
struct DuoActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var battery: Int
        var charging: Bool
        var linked: Bool
        var sims: [DuoPhoneSnapshot.Sim]
    }
    var device: String
}
#endif

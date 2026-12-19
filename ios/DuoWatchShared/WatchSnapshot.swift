import Foundation

/// Duo: what the iPhone hands the Apple Watch app (WatchConnectivity application context) and what the watch asks
/// back. Compiled into the iPhone app and the watch app.
struct WatchSnapshot: Codable, Equatable {
    struct Sim: Codable, Equatable, Hashable { var name: String; var balance: String? }
    struct Line: Codable, Equatable, Hashable { var text: String; var mine: Bool; var date: Date }
    struct Chat: Codable, Equatable, Identifiable {
        var id: Int64
        var name: String
        var address: String
        var unread: Int
        var lines: [Line]
        var last: Date
    }
    struct Recent: Codable, Equatable, Identifiable {
        var id: Int64
        var name: String
        var number: String
        /// 1 incoming, 2 outgoing, 3 missed, 5 declined (Android call log types).
        var type: Int
        var date: Date
    }

    var device: String
    var battery: Int
    var charging: Bool
    var linked: Bool
    var sims: [Sim]
    var chats: [Chat]
    var recents: [Recent]
    var canFind: Bool
    var finding: Bool
    var updated: Date
    var quick: [String]? = nil   // the owner's message templates

    static let key = "duo.watch"

    func encoded() -> [String: Any] {
        guard let d = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.key: d]
    }

    static func decode(_ context: [String: Any]) -> WatchSnapshot? {
        guard let d = context[key] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchSnapshot.self, from: d)
    }
}

/// Watch → iPhone requests (WCSession messages).
enum WatchRequest {
    static let reply = "reply"     // [reply: address, text: String]
    static let text = "text"
    static let find = "find"       // [find: Bool]
    static let read = "read"       // [read: thread id]
}

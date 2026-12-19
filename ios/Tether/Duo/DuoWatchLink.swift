import Foundation
import TetherCore
import WatchConnectivity

/// Duo: hands the Apple Watch app (DuoWatch) the latest conversations, calls and the Android phone's state, and does
/// what the watch asks (a reply, Find phone). Nothing happens without a paired watch with Duo installed.
@MainActor
final class DuoWatchLink: NSObject, WCSessionDelegate {
    static let shared = DuoWatchLink()
    private var pending: Task<Void, Never>?
    private var lastSent: WatchSnapshot?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Something the watch shows changed: send a new snapshot, at most every 3 seconds.
    func changed() {
        guard WCSession.isSupported(), pending == nil else { return }
        pending = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            pending = nil
            push()
        }
    }

    private func push() {
        let s = WCSession.default
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        let snap = snapshot(AppModel.shared)
        guard snap != lastSent else { return }
        lastSent = snap
        try? s.updateApplicationContext(snap.encoded())
    }

    private func snapshot(_ m: AppModel) -> WatchSnapshot {
        let st = m.status
        let convs = m.conversations.filter { DuoInbox.shared.folder(of: $0) == .inbox }.prefix(12)
        let threads = Set(convs.map(\.thread))
        var byThread: [Int64: [Sms]] = [:]
        for s in m.data.sms where threads.contains(s.thread) { byThread[s.thread, default: []].append(s) }
        let chats = convs.map { c -> WatchSnapshot.Chat in
            let lines = (byThread[c.thread] ?? []).sorted { $0.date < $1.date }.suffix(5).map {
                WatchSnapshot.Line(text: String(MessageText.plain($0.body).prefix(300)), mine: !$0.incoming,
                                   date: Date(timeIntervalSince1970: TimeInterval($0.date) / 1000))
            }
            return .init(id: c.thread, name: m.displayName(c.address).replacingOccurrences(of: "\u{2066}", with: "")
                            .replacingOccurrences(of: "\u{2069}", with: ""),
                         address: c.address, unread: c.unread, lines: Array(lines),
                         last: Date(timeIntervalSince1970: TimeInterval(c.last.date) / 1000))
        }
        let recents = m.data.recents.prefix(15).map {
            WatchSnapshot.Recent(id: $0.id, name: $0.name ?? m.formatted($0.num), number: $0.num, type: Int($0.type),
                                 date: Date(timeIntervalSince1970: TimeInterval($0.date) / 1000))
        }
        return WatchSnapshot(device: st?.device ?? "Android", battery: st?.battery ?? 0, charging: st?.charging ?? false,
                             linked: m.linkState.isConnected,
                             sims: (st?.sims ?? []).map { .init(name: $0.name, balance: DuoBalance.text(sub: $0.sub)) },
                             chats: Array(chats), recents: Array(recents), canFind: st?.tools?.find == true,
                             finding: m.finding, updated: Date(), quick: Array(DuoTemplates.list.prefix(8)))
    }

    private func handle(address: String?, text: String?, find: Bool?) {
        let m = AppModel.shared
        if let address, let text, m.linkState.isConnected {
            let sub = m.conversations.first { PhoneNumber.matchKey($0.address) == PhoneNumber.matchKey(address) }?.last.sub
            m.sendSms(to: address, body: text, sub: sub)
            changed()
        }
        if let find { m.setFinding(find); changed() }
    }

    nonisolated private func receive(_ message: [String: Any]) {
        let address = message[WatchRequest.reply] as? String
        let text = message[WatchRequest.text] as? String
        let find = message[WatchRequest.find] as? Bool
        Task { @MainActor in self.handle(address: address, text: text, find: find) }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.changed() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receive(message) }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) { receive(userInfo) }
}

import SwiftUI
import WatchConnectivity

/// Duo on the Apple Watch: the latest conversations with quick replies, recent calls, and the Android phone's
/// battery with Find phone. Everything goes through the iPhone (WatchConnectivity); the watch never talks to the
/// Android phone itself.
@main
struct DuoWatchApp: App {
    @StateObject private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                ChatsView().environmentObject(model)
                RecentsWatchView().environmentObject(model)
                PhoneWatchView().environmentObject(model)
            }
            .tabViewStyle(.page)
        }
    }
}

final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    @Published var snapshot: WatchSnapshot?
    @Published var reachable = false

    override init() {
        super.init()
        if let d = UserDefaults.standard.data(forKey: WatchSnapshot.key) {
            snapshot = try? JSONDecoder().decode(WatchSnapshot.self, from: d)
        }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func apply(_ context: [String: Any]) {
        guard let s = WatchSnapshot.decode(context) else { return }
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: WatchSnapshot.key) }
        DispatchQueue.main.async { self.snapshot = s }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        apply(session.receivedApplicationContext)
        DispatchQueue.main.async { self.reachable = session.isReachable }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { apply(context) }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.reachable = session.isReachable }
    }

    /// Sends a request to the iPhone: at once when it is reachable, else queued until it is.
    func send(_ message: [String: Any]) {
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        if s.isReachable { s.sendMessage(message, replyHandler: nil) { _ in s.transferUserInfo(message) } }
        else { s.transferUserInfo(message) }
    }

    func reply(to chat: WatchSnapshot.Chat, _ text: String) {
        send([WatchRequest.reply: chat.address, WatchRequest.text: text])
    }

    func find(_ on: Bool) { send([WatchRequest.find: on]) }
}

// MARK: - Screens

private let quickReplies: [String] = ["OK", "I'll call you back.", "On my way.", "I'm driving.", "Thanks!"].map { NSLocalizedString($0, comment: "quick reply") }

struct ChatsView: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        NavigationStack {
            List {
                if let chats = model.snapshot?.chats, !chats.isEmpty {
                    ForEach(chats) { c in
                        NavigationLink { ChatView(chat: c) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    if c.unread > 0 { Circle().fill(Color.accentColor).frame(width: 7, height: 7) }
                                    Text(c.name).font(.headline).lineLimit(1)
                                }
                                Text(c.lines.last?.text ?? "").font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                } else {
                    Text("Open Duo on the iPhone to see your messages.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Messages")
        }
    }
}

struct ChatView: View {
    @EnvironmentObject var model: WatchModel
    let chat: WatchSnapshot.Chat
    @State private var typed = ""
    @State private var sent = false
    /// The owner's templates from the iPhone, else the built-in ones.
    private var snapshotQuick: [String] { model.snapshot?.quick?.isEmpty == false ? model.snapshot!.quick! : quickReplies }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(chat.lines.enumerated()), id: \.offset) { _, l in
                    HStack {
                        if l.mine { Spacer(minLength: 16) }
                        Text(l.text).font(.footnote)
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(l.mine ? Color.accentColor : Color.gray.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
                        if !l.mine { Spacer(minLength: 16) }
                    }
                }
                if sent {
                    Label("Sent", systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green)
                }
                TextField("Reply", text: $typed).onSubmit { send(typed) }
                ForEach(snapshotQuick, id: \.self) { k in
                    Button { send(k) } label: { Text(k).font(.footnote) }
                }
            }
        }
        .navigationTitle(chat.name)
    }

    private func send(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        model.reply(to: chat, t)
        typed = ""
        sent = true
    }
}

struct RecentsWatchView: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.snapshot?.recents ?? []) { r in
                    HStack {
                        Image(systemName: r.type == 2 ? "phone.arrow.up.right" : r.type == 3 || r.type == 5 ? "phone.arrow.down.left" : "phone.arrow.down.left")
                            .foregroundStyle(r.type == 3 || r.type == 5 ? Color.red : Color.secondary)
                        VStack(alignment: .leading) {
                            Text(r.name).font(.headline).lineLimit(1).foregroundStyle(r.type == 3 ? Color.red : Color.primary)
                            Text(r.date, style: .relative).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Recents")
        }
    }
}

struct PhoneWatchView: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        ScrollView {
            if let s = model.snapshot {
                VStack(spacing: 10) {
                    ZStack {
                        Circle().stroke(Color.accentColor.opacity(0.25), lineWidth: 8)
                        Circle().trim(from: 0, to: CGFloat(s.battery) / 100)
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text("\(s.battery)%").font(.title3.weight(.bold))
                            if s.charging { Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.green) }
                        }
                    }
                    .frame(width: 76, height: 76)
                    Text(s.device).font(.headline)
                    Label(s.linked ? "Linked" : "Not linked", systemImage: s.linked ? "link" : "link.badge.plus")
                        .font(.footnote).foregroundStyle(s.linked ? Color.green : Color.orange)
                    ForEach(s.sims, id: \.self) { sim in
                        HStack { Text(sim.name).font(.footnote); Spacer(); Text(sim.balance ?? "").font(.footnote).foregroundStyle(.secondary) }
                    }
                    if s.canFind {
                        Button { model.find(!s.finding) } label: {
                            Label(s.finding ? "Stop ringing" : "Ring phone", systemImage: "bell.and.waves.left.and.right")
                        }
                        .tint(s.finding ? .red : .accentColor)
                        .disabled(!s.linked)
                    }
                }
            } else {
                Text("Open Duo on the iPhone.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Phone")
    }
}

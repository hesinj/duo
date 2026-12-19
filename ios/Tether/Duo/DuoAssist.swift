import Foundation
import Perception
import SwiftUI
import TetherCore
import UserNotifications

/// Duo: auto-reply and nuisance callers, kept on the Android phone (android/.../duo/DuoAssist.kt), extension
/// `x.com.hesamnejati.duo/1`. Its status says the auto-reply settings and the reported or suspected numbers.
final class DuoAssistExtension: TetherExtension {
    struct AutoReply: Codable, Equatable {
        var on: Bool; var text: String; var calls: Bool; var sms: Bool; var contactsOnly: Bool
        static let off = AutoReply(on: false, text: "", calls: true, sms: true, contactsOnly: false)
    }
    struct AutoReplySet: Encodable { var on: Bool?; var text: String?; var calls: Bool?; var sms: Bool?; var contactsOnly: Bool? }
    struct Spam: Encodable { var num: String; var spam: Bool }

    static let ID = "x.com.hesamnejati.duo"
    let id = DuoAssistExtension.ID
    var types: Set<String> { [id + ".autoreply", id + ".spam", id + ".clip"] }
    private weak var model: AppModel?

    init(model: AppModel) { self.model = model }

    func received(_ message: ExtensionMessage, on session: ExtensionSession) throws {
        // Answers carry the new settings; the next status says the same, so nothing else to do.
    }

    /// Sends new auto-reply settings; false when the Android phone is not linked or has an older Duo.
    @discardableResult func setAutoReply(_ a: AutoReplySet) -> Bool {
        guard let s = model?.extensions.session(for: self) else { return false }
        return s.request(id + ".autoreply", a) != nil
    }

    @discardableResult func report(_ number: String, spam: Bool) -> Bool {
        guard let s = model?.extensions.session(for: self) else { return false }
        return s.request(id + ".spam", Spam(num: number, spam: spam)) != nil
    }
}

extension AppModel {
    private var assistStatus: JSONValue? { status?.ext?[DuoAssistExtension.ID] }

    /// The Android phone's auto-reply, nil when its Duo does not have it (or this link did not agree it).
    var duoAutoReply: DuoAssistExtension.AutoReply? {
        guard let a = assistStatus?["autoreply"] else { return nil }
        let on: Bool = a["on"]?.bool ?? false
        let text: String = a["text"]?.string ?? ""
        let calls: Bool = a["calls"]?.bool ?? true
        let sms: Bool = a["sms"]?.bool ?? true
        let contactsOnly: Bool = a["contactsOnly"]?.bool ?? false
        return DuoAssistExtension.AutoReply(on: on, text: text, calls: calls, sms: sms, contactsOnly: contactsOnly)
    }

    /// Match keys of the reported and suspected nuisance callers.
    var duoSpamKeys: Set<String> {
        guard case .array(let a)? = assistStatus?["spam"] else { return [] }
        return Set(a.compactMap { $0.string })
    }

    func isSpam(_ number: String) -> Bool {
        let k = PhoneNumber.matchKey(number)
        return !k.isEmpty && duoSpamKeys.contains(k)
    }

    /// Changes the auto-reply at once in the shown status; the Android phone's next status confirms it.
    func setAutoReply(on: Bool? = nil, text: String? = nil, calls: Bool? = nil, sms: Bool? = nil, contactsOnly: Bool? = nil) {
        guard assist.setAutoReply(.init(on: on, text: text, calls: calls, sms: sms, contactsOnly: contactsOnly)) else { return }
        duoPatchStatus { st in
            guard var ext = st.ext, case .object(var o)? = ext[DuoAssistExtension.ID], case .object(var a)? = o["autoreply"] else { return }
            if let on { a["on"] = .bool(on) }
            if let text { a["text"] = .string(text) }
            if let calls { a["calls"] = .bool(calls) }
            if let sms { a["sms"] = .bool(sms) }
            if let contactsOnly { a["contactsOnly"] = .bool(contactsOnly) }
            o["autoreply"] = .object(a); ext[DuoAssistExtension.ID] = .object(o); st.ext = ext
        }
    }

    func reportSpam(_ number: String, _ spam: Bool) {
        guard assist.report(number, spam: spam) else { return }
        let k = PhoneNumber.matchKey(number)
        var keys = duoSpamKeys
        if spam { keys.insert(k) } else { keys.remove(k) }
        duoPatchStatus { st in
            guard var ext = st.ext, case .object(var o)? = ext[DuoAssistExtension.ID] else { return }
            o["spam"] = .array(keys.sorted().map { .string($0) }); ext[DuoAssistExtension.ID] = .object(o); st.ext = ext
        }
    }
}

// MARK: - Alerts: the Android phone's battery and a phone left behind

enum DuoAlerts {
    static let batteryKey = "duo.alert.battery"
    static let leftKey = "duo.alert.left"
    static var battery: Bool { UserDefaults.standard.object(forKey: batteryKey) as? Bool ?? true }
    static var leftBehind: Bool { UserDefaults.standard.object(forKey: leftKey) as? Bool ?? false }

    private static var warnedBattery = false
    private static var lostAt: Date?
    private static var lostTask: Task<Void, Never>?

    /// Battery at 15 % or less and not charging: one notification, again only after it charged past 30 %.
    static func status(_ s: StatusBody) {
        if s.charging || s.battery > 30 { warnedBattery = false; return }
        guard battery, !warnedBattery, s.battery <= 15 else { return }
        warnedBattery = true
        notify(id: "duo-battery", title: String(localized: "Android phone battery low"),
               body: String(localized: "\(s.device) has \(s.battery)% left. Charge it to keep calls and texts coming to this iPhone."))
    }

    /// Link lost and not back within 2 minutes: maybe the Android phone stayed behind.
    @MainActor static func link(connected: Bool, device: String?) {
        lostTask?.cancel(); lostTask = nil
        guard !connected else { lostAt = nil; return }
        guard leftBehind else { return }
        lostAt = Date()
        lostTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(120))
            guard !Task.isCancelled, !AppModel.shared.linkState.isConnected, AppModel.shared.isPaired else { return }
            notify(id: "duo-left", title: String(localized: "Android phone out of reach"),
                   body: String(localized: "\(device ?? "Your Android phone") is no longer near this iPhone. Did you leave it behind?"))
        }
    }

    private static func notify(id: String, title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }
}

// MARK: - Carrier balance

enum DuoBalance {
    struct Entry: Codable { var amount: Int64; var unit: String; var date: Date }
    /// The SIM a balance code was sent for by the Balance button, so its answer is filed under that SIM.
    static var pendingSub: Int?

    private static func key(_ sub: Int) -> String { "duo.balance.\(sub)" }

    static func entry(sub: Int) -> Entry? {
        guard let d = UserDefaults.standard.data(forKey: key(sub)) else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: d)
    }

    /// "۱۲۵٬۴۰۰ ریال" for the widget and the SIM card.
    static func text(sub: Int) -> String? {
        entry(sub: sub).map { DuoStyle.rials($0.amount) + " " + $0.unit }
    }

    /// The owner's code for a SIM, else the carrier's.
    static func code(sub: Int, op: DuoOperator?) -> String? {
        UserDefaults.standard.string(forKey: "duo.balanceCode.\(sub)") ?? op?.balanceCode
    }

    static func setCode(_ code: String, sub: Int) { UserDefaults.standard.set(code, forKey: "duo.balanceCode.\(sub)") }

    /// A carrier answer arrived: keep the credit when it answers a Balance tap.
    static func answer(_ text: String?) {
        guard let sub = pendingSub, let text else { return }
        pendingSub = nil
        guard let b = UssdBalance.parse(text) else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(Entry(amount: b.amount, unit: b.unit, date: Date())), forKey: key(sub))
    }
}

// MARK: - The Phone card at the top of the Link tab

/// The Android phone at a glance: name, battery ring, and each SIM with its carrier's colour, signal and credit.
struct DuoPhoneCard: View {
    @Environment(\.appModel) private var model
    let status: StatusBody
    @State private var editing: SimInfo?
    @State private var code = ""

    var body: some View { WithPerceptionTracking { content } }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.25), lineWidth: 6)
                    Circle().trim(from: 0, to: CGFloat(status.battery) / 100)
                        .stroke(status.battery <= 15 && !status.charging ? Color.red : Color.white,
                                style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: status.charging ? "bolt.fill" : "iphone.gen3").font(.headline)
                }
                .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(status.device).font(.title3.weight(.bold)).lineLimit(1)
                    HStack(spacing: 6) {
                        Text("Battery")
                        Text("\(status.battery)%").monospacedDigit()
                        if status.charging { Image(systemName: "bolt.fill").font(.caption) }
                    }
                    .font(.subheadline).opacity(0.9)
                }
                Spacer()
                Circle().fill(model.linkState.isConnected ? Color.green : Color.orange).frame(width: 10, height: 10)
                    .shadow(color: model.linkState.isConnected ? Color.green : Color.orange, radius: 4)
                    .accessibilityLabel(Text(model.linkState.isConnected ? "Linked" : "Not linked"))
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(DuoStyle.brand, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            ForEach(status.sims) { sim in simRow(sim) }
        }
        .padding(.vertical, 6)
        .alert("Balance code", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("*140*11#", text: $code).keyboardType(.numbersAndPunctuation)
            Button("Save") { if let s = editing, UssdCode.isValid(code) { DuoBalance.setCode(code, sub: s.sub) }; editing = nil }
            Button("Cancel", role: .cancel) { editing = nil }
        } message: {
            Text("The carrier code that answers with this SIM's credit.")
        }
    }

    private func simRow(_ sim: SimInfo) -> some View {
        let op = DuoOperator.detect(carrier: sim.carrier, number: sim.number)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                OperatorBadge(op: op, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("SIM \(sim.slot + 1) · \(sim.name)").font(.subheadline.weight(.semibold))
                    HStack(spacing: 6) {
                        SimStatus(sim: sim, showName: false)
                        if let op { Text(DuoStyle.name(op)) } else { Text(sim.carrier) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let b = DuoBalance.entry(sub: sim.sub) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(DuoStyle.rials(b.amount)).font(.subheadline.weight(.bold).monospacedDigit())
                        Text(b.unit).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if model.status?.tools?.ussd == true {
                HStack(spacing: 8) {
                    if let c = DuoBalance.code(sub: sim.sub, op: op) {
                        pill("Balance", "creditcard") { DuoBalance.pendingSub = sim.sub; model.startUssd(c, sub: sim.sub) }
                    }
                    if let op {
                        pill("Internet packages", "antenna.radiowaves.left.and.right") { model.startUssd(op.packagesCode, sub: sim.sub) }
                    }
                    Spacer()
                    Button { code = DuoBalance.code(sub: sim.sub, op: op) ?? ""; editing = sim } label: { Image(systemName: "slider.horizontal.3") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Balance code"))
                }
                .disabled(!model.linkState.isConnected || model.ussdPending)
            }
        }
        .padding(12)
        .background((op.map(DuoStyle.color) ?? Color.accentColor).opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func pill(_ title: LocalizedStringKey, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color(.tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Settings in the Link tab

/// Auto-reply (kept on the Android phone) and this iPhone's alerts.
struct DuoAssistSection: View {
    @Environment(\.appModel) private var model
    @AppStorage(DuoAlerts.batteryKey) private var batteryAlert = true
    @AppStorage(DuoAlerts.leftKey) private var leftAlert = false
    @State private var editingText = false
    @State private var draft = ""

    var body: some View { WithPerceptionTracking { content } }

    @ViewBuilder private var content: some View {
        if let a = model.duoAutoReply {
            Section {
                Toggle(isOn: Binding(get: { a.on }, set: { on in
                    model.setAutoReply(on: on, text: a.text.isEmpty ? String(localized: "I'm driving right now, I'll call you back soon.") : nil)
                })) {
                    Label("Reply automatically", systemImage: "car.fill")
                }
                .tint(.accentColor)
                .disabled(!model.linkState.isConnected)
                if a.on {
                    Button { draft = a.text; editingText = true } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Message").font(.caption).foregroundStyle(.secondary)
                            Text(a.text).foregroundStyle(.primary)
                        }
                    }
                    Toggle("Missed calls", isOn: Binding(get: { a.calls }, set: { model.setAutoReply(calls: $0) }))
                    Toggle("Texts", isOn: Binding(get: { a.sms }, set: { model.setAutoReply(sms: $0) }))
                    Toggle("Only my contacts", isOn: Binding(get: { a.contactsOnly }, set: { model.setAutoReply(contactsOnly: $0) }))
                }
                NavigationLink { DuoSpamListView() } label: {
                    LabeledContent {
                        Text(model.duoSpamKeys.count.formatted(.number.locale(DuoDate.locale)))
                    } label: {
                        Label("Nuisance callers", systemImage: "exclamationmark.shield")
                    }
                }
            } header: {
                Text("Auto-reply")
            } footer: {
                Text("Sent by the Android phone from the SIM the call or text came in on, once every 2 hours per number; never to short codes or advertising numbers.")
            }
            .alert("Message", isPresented: $editingText) {
                TextField("Message", text: $draft)
                Button("Save") {
                    let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { model.setAutoReply(text: t) }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        Section {
            Toggle(isOn: $batteryAlert) { Label("Low battery", systemImage: "battery.25") }
            Toggle(isOn: $leftAlert) { Label("Phone left behind", systemImage: "figure.walk.departure") }
            if model.status?.tools?.find == true {
                Button { model.setFinding(!model.finding) } label: {
                    Label(model.finding ? "Stop ringing" : "Ring the Android phone", systemImage: "bell.and.waves.left.and.right")
                }
                .disabled(!model.linkState.isConnected)
            }
        } header: {
            Text("Alerts")
        } footer: {
            Text("A notification when the Android phone's battery runs low, or when it has been out of reach for 2 minutes.")
        }
    }
}

/// Reported and suspected nuisance callers, with a way to clear one.
struct DuoSpamListView: View {
    @Environment(\.appModel) private var model

    var body: some View {
        WithPerceptionTracking {
            List {
                let keys = model.duoSpamKeys.sorted()
                if keys.isEmpty {
                    Text("No nuisance callers").foregroundStyle(.secondary)
                }
                ForEach(keys, id: \.self) { k in
                    HStack {
                        Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.orange)
                        Text(model.displayName(model.data.recents.first { PhoneNumber.matchKey($0.num) == k }?.num ?? k))
                        Spacer()
                        Button("Not spam") { model.reportSpam(k, false) }.buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("Nuisance callers")
        }
    }
}

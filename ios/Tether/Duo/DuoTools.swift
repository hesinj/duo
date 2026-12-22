import AppIntents
import Perception
import SwiftUI
import TetherCore
import UIKit
import UserNotifications

// MARK: - Send later (the Android phone keeps the text and sends it at its time: sms.schedule)

@MainActor @Perceptible
final class DuoSchedule {
    static let shared = DuoSchedule()
    private(set) var items: [SmsScheduled.Item] = []

    var available: Bool { AppModel.shared.status?.tools?.schedule == true }

    func received(_ b: SmsScheduled) {
        items = b.items
        if let e = b.err { AppModel.shared.lastError = e }
    }

    func add(to: String, body: String, at: Date, sub: Int?) {
        let id = UUID().uuidString
        let item = SmsSchedule(id: id, to: to, body: body, at: Int64(at.timeIntervalSince1970 * 1000), sub: sub)
        _ = AppModel.shared.send(MsgType.smsSchedule, item, expectReply: true)
    }

    func remove(_ id: String) {
        _ = AppModel.shared.send(MsgType.smsUnschedule, SmsUnschedule(id: id), expectReply: true)
    }
}

struct DuoSendLaterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let address: String
    let text: String
    let sub: Int?
    let done: () -> Void
    @State private var date = Date().addingTimeInterval(3600)

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Send at", selection: $date, in: Date().addingTimeInterval(60)..., displayedComponents: [.date, .hourAndMinute])
                    Text(text).foregroundStyle(.secondary).lineLimit(5)
                } footer: {
                    Text("The Android phone sends it at that time, even if this iPhone is away. It has to be on and have signal.")
                }
            }
            .navigationTitle("Send later")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Schedule") {
                        DuoSchedule.shared.add(to: address, body: text.trimmingCharacters(in: .whitespacesAndNewlines), at: date, sub: sub)
                        done(); dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct DuoScheduledView: View {
    var body: some View { WithPerceptionTracking { content } }

    private var content: some View {
        List {
            ForEach(DuoSchedule.shared.items, id: \.id) { i in
                VStack(alignment: .leading, spacing: 3) {
                    Text(AppModel.shared.displayName(i.to)).font(.headline)
                    Text(i.body).lineLimit(3).foregroundStyle(.secondary)
                    Label(Date(timeIntervalSince1970: Double(i.at) / 1000).formatted(date: .abbreviated, time: .shortened),
                          systemImage: "clock").font(.caption).foregroundStyle(.secondary)
                    if let e = i.err { Text(e).font(.caption).foregroundStyle(.red) }
                }
                .swipeActions {
                    Button(role: .destructive) { DuoSchedule.shared.remove(i.id) } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
        .overlay { if DuoSchedule.shared.items.isEmpty { EmptyStateView("Nothing scheduled", systemImage: "clock") } }
        .navigationTitle("Scheduled texts")
    }
}

// MARK: - Message templates (also the Apple Watch's quick replies)

enum DuoTemplates {
    static let key = "duo.templates"
    static var defaults: [String] {
        ["OK", "I'll call you back.", "On my way.", "I'm driving.", "Thanks!"].map { NSLocalizedString($0, comment: "quick reply") }
    }
    static var list: [String] {
        get { UserDefaults.standard.stringArray(forKey: key) ?? defaults }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            Task { @MainActor in DuoWatchLink.shared.changed(); Notifications.shared.registerCategories() }
        }
    }
}

struct DuoTemplatesView: View {
    @State private var items = DuoTemplates.list

    var body: some View {
        List {
            Section {
                ForEach(items.indices, id: \.self) { i in
                    TextField("Message", text: $items[i], axis: .vertical)
                }
                .onDelete { items.remove(atOffsets: $0) }
                .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                Button { items.append("") } label: { Label("Add a message", systemImage: "plus.circle") }
            } footer: {
                Text("Pick one with the quote button next to the text field. The Apple Watch offers the same messages.")
            }
            Section {
                Button("Reset to the original messages", role: .destructive) { items = DuoTemplates.defaults }
            }
        }
        .navigationTitle("Message templates")
        .toolbar { EditButton() }
        .onChangeCompat(of: items) { new in DuoTemplates.list = new.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
    }
}

// MARK: - The owner's USSD codes

struct DuoUssdItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var code: String
}

enum DuoUssdCodes {
    static let key = "duo.ussd.codes"
    static var list: [DuoUssdItem] {
        get { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([DuoUssdItem].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }
}

struct DuoUssdListView: View {
    @Environment(\.appModel) private var model
    @State private var items = DuoUssdCodes.list
    @State private var adding = false
    @State private var title = ""
    @State private var code = ""

    var body: some View { WithPerceptionTracking { content } }

    private var content: some View {
        List {
            Section {
                ForEach(items) { i in
                    Button { model.startUssd(i.code, sub: nil) } label: {
                        HStack {
                            Text(i.title)
                            Spacer()
                            Text(i.code).foregroundStyle(.secondary).environment(\.layoutDirection, .leftToRight)
                        }
                    }
                    .disabled(!model.linkState.isConnected)
                }
                .onDelete { items.remove(atOffsets: $0); DuoUssdCodes.list = items }
            } footer: {
                Text("Your own carrier and bank codes. A tap runs the code on the Android phone and shows the answer here.")
            }
        }
        .overlay { if items.isEmpty { EmptyStateView("No codes yet", systemImage: "number.square") } }
        .navigationTitle("USSD codes")
        .toolbar { Button { title = ""; code = ""; adding = true } label: { Image(systemName: "plus") } }
        .alert("New code", isPresented: $adding) {
            TextField("Name", text: $title)
            TextField("*100#", text: $code).keyboardType(.numbersAndPunctuation)
            Button("Add") {
                let c = code.trimmingCharacters(in: .whitespaces)
                guard UssdCode.isValid(c) else { return }
                items.append(DuoUssdItem(title: title.isEmpty ? c : title, code: c))
                DuoUssdCodes.list = items
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

// MARK: - The SIM each number was last called with

enum DuoSimMemory {
    private static func key(_ n: String) -> String { "duo.callSim." + PhoneNumber.matchKey(n) }
    static func remember(_ number: String, sub: Int?) {
        guard let sub, !PhoneNumber.matchKey(number).isEmpty else { return }
        UserDefaults.standard.set(sub, forKey: key(number))
    }
    static func sub(for number: String) -> Int? {
        guard !PhoneNumber.matchKey(number).isEmpty else { return nil }
        return UserDefaults.standard.object(forKey: key(number)) as? Int
    }
}

// MARK: - A week in numbers

struct DuoStatsView: View {
    @Environment(\.appModel) private var model

    var body: some View { WithPerceptionTracking { content } }

    private struct Day: Identifiable { let id: Int; let label: String; let count: Int }

    private var cutoff: Int64 { Int64(Date().addingTimeInterval(-7 * 86400).timeIntervalSince1970 * 1000) }
    private var calls: [CallEntry] { model.data.recents.filter { $0.date >= cutoff } }
    private var texts: [Sms] { model.data.sms.filter { $0.date >= cutoff && $0.id > 0 } }

    private var days: [Day] {
        let cal = Calendar.current
        return (0..<7).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: Date())!
            let n = calls.filter { cal.isDate(Date(timeIntervalSince1970: Double($0.date) / 1000), inSameDayAs: d) }.count
                + texts.filter { cal.isDate(Date(timeIntervalSince1970: Double($0.date) / 1000), inSameDayAs: d) }.count
            return Day(id: back, label: d.formatted(.dateTime.weekday(.narrow)), count: n)
        }
    }

    private var topPeople: [(String, Int)] {
        var count: [String: (String, Int)] = [:]
        for c in calls where !c.num.isEmpty {
            let k = PhoneNumber.matchKey(c.num)
            count[k] = (model.displayName(c.num), (count[k]?.1 ?? 0) + 1)
        }
        for m in texts where !m.addr.isEmpty {
            let k = PhoneNumber.matchKey(m.addr)
            count[k] = (model.displayName(m.addr), (count[k]?.1 ?? 0) + 1)
        }
        return count.values.sorted { $0.1 > $1.1 }.prefix(3).map { ($0.0, $0.1) }
    }

    private func number(_ n: Int) -> String { n.formatted(.number.locale(DuoDate.locale)) }

    private var content: some View {
        let talk = calls.filter { $0.type != 3 }.reduce(0) { $0 + $1.dur }
        let peak = max(days.map(\.count).max() ?? 1, 1)
        return ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    tile(number(calls.count), "Calls", "phone.fill")
                    tile(number(texts.count), "Texts", "message.fill")
                }
                HStack(spacing: 12) {
                    tile(number(talk / 60), "Minutes talking", "clock.fill")
                    tile(number(calls.filter { $0.type == 3 }.count), "Missed", "phone.down.fill")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Each day").font(.headline)
                    HStack(alignment: .bottom, spacing: 10) {
                        ForEach(days) { d in
                            VStack(spacing: 4) {
                                Capsule().fill(DuoStyle.brand).frame(height: max(6, 90 * CGFloat(d.count) / CGFloat(peak)))
                                Text(d.label).font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .bottom)
                        }
                    }
                    .frame(height: 112, alignment: .bottom)
                }
                .duoCard()
                if !topPeople.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Most in touch").font(.headline)
                        ForEach(topPeople, id: \.0) { p in
                            HStack { Text(p.0); Spacer(); Text(number(p.1)).foregroundStyle(.secondary) }
                        }
                    }
                    .duoCard()
                }
            }
            .padding()
        }
        .navigationTitle("This week")
    }

    private func tile(_ value: String, _ title: LocalizedStringKey, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).foregroundStyle(DuoStyle.brand)
            Text(value).font(.system(size: 30, weight: .bold, design: .rounded))
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .duoCard()
    }
}

// MARK: - Export a conversation

enum DuoExport {
    @MainActor static func text(for c: Conversation) -> String {
        let m = AppModel.shared
        let name = m.displayName(c.address)
        let lines = m.messages(thread: c.thread).map { s -> String in
            let who = s.incoming ? name : String(localized: "Me")
            let when = Date(timeIntervalSince1970: Double(s.date) / 1000).formatted(date: .numeric, time: .shortened)
            return "[\(when)] \(who): \(MessageText.plain(s.body))"
        }
        return ([name, ""] + lines).joined(separator: "\n")
    }
}

// MARK: - Focus filter and ringer shortcuts

enum DuoFocus {
    static let key = "duo.focus.pinned"
    static var onlyPinned: Bool { UserDefaults.standard.bool(forKey: key) }
    /// Whether a text from [address] may notify now: always, except in a Focus set to pinned conversations only.
    static func allows(address: String) -> Bool {
        guard onlyPinned else { return true }
        let k = PhoneNumber.matchKey(address)
        let pinned = Set(UserDefaults.standard.stringArray(forKey: "duo.inbox.pinned") ?? [])
        return pinned.contains(k.isEmpty ? address.lowercased() : k)
    }
}

struct DuoFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Duo Notifications"
    static let description: IntentDescription? = IntentDescription("Limits which texts notify you while this Focus is on.")

    @Parameter(title: "Pinned conversations only", default: false)
    var onlyPinned: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "Duo", subtitle: onlyPinned ? LocalizedStringResource("Pinned conversations only") : LocalizedStringResource("All conversations"))
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(onlyPinned, forKey: DuoFocus.key)
        return .result()
    }
}

enum DuoRingerMode: String, AppEnum {
    case normal, vibrate, silent
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Ringer mode")
    static let caseDisplayRepresentations: [DuoRingerMode: DisplayRepresentation] = [
        .normal: "Ring", .vibrate: "Vibrate", .silent: "Silent",
    ]
}

struct SetRingerIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Android Ringer"
    static let description = IntentDescription("Sets the Android phone to ring, vibrate or stay silent.")
    static let openAppWhenRun = false

    @Parameter(title: "Mode") var mode: DuoRingerMode
    init() {}
    init(mode: DuoRingerMode) { self.mode = mode }
    static var parameterSummary: some ParameterSummary { Summary("Set the Android phone to \(\.$mode)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard await duoLinked() else { return .result(dialog: "The Android phone is not linked. Open Duo and try again.") }
        guard AppModel.shared.status?.tools?.ringer == true else { return .result(dialog: "This Android phone cannot change its ringer from here.") }
        AppModel.shared.setRinger(mode.rawValue)
        return .result(dialog: "Done.")
    }
}

// MARK: - Missed-call reminder and clipboard

extension DuoAlerts {
    static let missedKey = "duo.alert.missed"
    static var remindMissed: Bool { UserDefaults.standard.bool(forKey: missedKey) }

    private static func reminderId(_ number: String) -> String { "duo-remind-" + PhoneNumber.matchKey(number) }

    /// A missed call nobody called back an hour later: one reminder.
    @MainActor static func remind(_ c: CallEntry, name: String) {
        guard remindMissed, !PhoneNumber.matchKey(c.num).isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Call back \(name)?")
        content.body = String(localized: "You missed a call an hour ago and have not called back.")
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: reminderId(c.num), content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)))
    }

    static func cancelReminder(_ number: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [reminderId(number)])
    }
}

extension DuoAssistExtension {
    /// The text on this iPhone's clipboard, put on the Android phone's clipboard.
    @discardableResult func sendClip(_ text: String) -> Bool {
        guard let s = model?.extensions.session(for: self) else { return false }
        return s.request(id + ".clip", ["text": String(text.prefix(20_000))]) != nil
    }
}

struct DuoToolsSection: View {
    @Environment(\.appModel) private var model
    @AppStorage(DuoAlerts.missedKey) private var missed = false

    var body: some View {
        WithPerceptionTracking {
            Section {
                NavigationLink { DuoAppearanceView() } label: { Label("Appearance", systemImage: "paintpalette") }
                NavigationLink { DuoSearchView() } label: { Label("Search", systemImage: "magnifyingglass") }
                NavigationLink { DuoNotesListView() } label: { Label("Call notes", systemImage: "note.text") }
                NavigationLink { DuoTagsView() } label: { Label("Contact tags", systemImage: "tag") }
                NavigationLink { DuoWorkView() } label: { Label("Work hours", systemImage: "briefcase") }
                NavigationLink { DuoBackupView() } label: { Label("Backup", systemImage: "externaldrive") }
                if DuoSchedule.shared.available {
                    NavigationLink { DuoScheduledView() } label: {
                        Label("Scheduled texts", systemImage: "clock.badge")
                    }
                }
                NavigationLink { DuoTemplatesView() } label: { Label("Message templates", systemImage: "text.quote") }
                NavigationLink { DuoUssdListView() } label: { Label("USSD codes", systemImage: "number.square") }
                NavigationLink { DuoStatsView() } label: { Label("This week", systemImage: "chart.bar.xaxis") }
                Button {
                    if let s = UIPasteboard.general.string, !s.isEmpty {
                        let ok = model.assist.sendClip(s)
                        model.flash(ok ? String(localized: "Sent to the Android phone") : String(localized: "Not sent"))
                    } else { model.flash(String(localized: "The clipboard is empty")) }
                } label: { Label("Send clipboard to the Android phone", systemImage: "doc.on.clipboard") }
                    .disabled(!model.linkState.isConnected)
                Toggle(isOn: $missed) { Label("Remind me about missed calls", systemImage: "bell.badge") }
            } header: {
                Text("Duo tools")
            } footer: {
                Text("Reminders come an hour after a missed call, and not if you called back. In a Focus, add the Duo filter to be notified only by pinned conversations.")
            }
        }
    }
}

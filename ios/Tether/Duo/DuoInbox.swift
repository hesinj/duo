import Perception
import SwiftUI
import TetherCore

/// Duo: the iPhone's own order of the conversations: pinned on top, archived and advertising texts in folders of their
/// own. Kept on this iPhone only (the Android phone's SMS store has no such flags).
enum DuoFolder: String, CaseIterable, Identifiable {
    case inbox, promotions, archived
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self { case .inbox: return "All"; case .promotions: return "Promotions"; case .archived: return "Archived" }
    }
    var icon: String {
        switch self { case .inbox: return "tray"; case .promotions: return "megaphone"; case .archived: return "archivebox" }
    }
}

@MainActor @Perceptible
final class DuoInbox {
    static let shared = DuoInbox()

    private(set) var pinned: Set<String>
    private(set) var archived: Set<String>
    /// The owner's own choice per sender: true = promotion, false = never a promotion.
    private(set) var promo: [String: Bool]

    private init() {
        let d = UserDefaults.standard
        pinned = Set(d.stringArray(forKey: "duo.inbox.pinned") ?? [])
        archived = Set(d.stringArray(forKey: "duo.inbox.archived") ?? [])
        promo = d.dictionary(forKey: "duo.inbox.promo") as? [String: Bool] ?? [:]
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(Array(pinned), forKey: "duo.inbox.pinned")
        d.set(Array(archived), forKey: "duo.inbox.archived")
        d.set(promo, forKey: "duo.inbox.promo")
    }

    /// One key per sender: the number's match key, or the sender name for senders with letters.
    static func key(_ address: String) -> String {
        let k = PhoneNumber.matchKey(address)
        return k.isEmpty ? address.lowercased() : k
    }

    func isPinned(_ c: Conversation) -> Bool { pinned.contains(Self.key(c.address)) }
    func isArchived(_ c: Conversation) -> Bool { archived.contains(Self.key(c.address)) }
    func isPromotion(_ c: Conversation) -> Bool {
        promo[Self.key(c.address)] ?? DuoPromo.isPromotion(address: c.address, lastBody: c.last.body)
    }

    func setPinned(_ c: Conversation, _ on: Bool) {
        let k = Self.key(c.address)
        if on { pinned.insert(k); archived.remove(k) } else { pinned.remove(k) }
        save(); DuoHaptics.tap(.medium)
    }

    func setArchived(_ c: Conversation, _ on: Bool) {
        let k = Self.key(c.address)
        if on { archived.insert(k); pinned.remove(k) } else { archived.remove(k) }
        save(); DuoHaptics.tap(.medium)
    }

    func setPromotion(_ c: Conversation, _ on: Bool) { promo[Self.key(c.address)] = on; save() }

    func folder(of c: Conversation) -> DuoFolder {
        if isArchived(c) { return .archived }
        if isPinned(c) { return .inbox }
        return isPromotion(c) ? .promotions : .inbox
    }

    /// The conversations of [folder], pinned ones first in the inbox (each group keeps the newest-first order).
    func arrange(_ list: [Conversation], folder: DuoFolder) -> [Conversation] {
        let inFolder = list.filter { self.folder(of: $0) == folder }
        guard folder == .inbox else { return inFolder }
        return inFolder.filter(isPinned) + inFolder.filter { !isPinned($0) }
    }

    func unread(in folder: DuoFolder, of list: [Conversation]) -> Int {
        list.filter { self.folder(of: $0) == folder && $0.unread > 0 }.count
    }
}

/// The row of folder chips above the conversations, with the bank summary and group text at its end.
struct DuoFolderBar: View {
    @Environment(\.appModel) private var model
    @Binding var folder: DuoFolder
    var openBank: () -> Void
    var openGroup: () -> Void
    private var inbox: DuoInbox { DuoInbox.shared }

    var body: some View {
        WithPerceptionTracking {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(DuoFolder.allCases) { f in
                        DuoChip(title: f.title, systemImage: f.icon,
                                count: f == .inbox ? 0 : inbox.unread(in: f, of: model.conversations),
                                selected: folder == f) { withAnimation(.easeInOut(duration: 0.2)) { folder = f } }
                            .accessibilityIdentifier("duo.folder.\(f.rawValue)")
                    }
                    Divider().frame(height: 22)
                    DuoChip(title: "Bank", systemImage: "creditcard", selected: false, action: openBank)
                        .accessibilityIdentifier("duo.bank")
                    DuoChip(title: "Group text", systemImage: "person.3", selected: false, action: openGroup)
                        .accessibilityIdentifier("duo.group")
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
            }
        }
    }
}

// MARK: - Bank summary

/// Deposits and withdrawals read from the banks' texts, month by month, with the totals on a gradient card.
struct DuoBankView: View {
    @Environment(\.appModel) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var monthOffset = 0

    private struct Row: Identifiable { let id: Int64; let sender: String; let txn: BankTxn }

    private var allRows: [Row] {
        model.data.sms.lazy.filter { $0.incoming }.compactMap { s in
            BankSms.parse(s.body, date: Date(timeIntervalSince1970: TimeInterval(s.date) / 1000))
                .map { Row(id: s.id, sender: model.displayName(s.addr), txn: $0) }
        }.sorted { $0.txn.date > $1.txn.date }
    }

    private var monthStart: Date {
        let cal = DuoDate.calendar
        let start = cal.dateInterval(of: .month, for: Date())?.start ?? Date()
        return cal.date(byAdding: .month, value: -monthOffset, to: start) ?? start
    }

    private var rows: [Row] {
        let cal = DuoDate.calendar
        guard let iv = cal.dateInterval(of: .month, for: monthStart) else { return [] }
        return allRows.filter { iv.contains($0.txn.date) }
    }

    var body: some View { WithPerceptionTracking { content } }

    private var content: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    let list = rows
                    let total = BankSms.total(list.map(\.txn))
                    summary(total)
                    if list.isEmpty {
                        EmptyStateView(LocalizedStringKey("No bank texts this month"), systemImage: "creditcard",
                                       description: Text("Deposits and withdrawals from your banks' texts show here."))
                            .frame(minHeight: 220)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(list) { r in
                                row(r)
                                if r.id != list.last?.id { Divider().padding(.leading, 56) }
                            }
                        }
                        .duoCard(padding: 4)
                    }
                    Text("Read on this iPhone from the texts only; nothing leaves it.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Bank")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func summary(_ m: BankSms.Month) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { withAnimation { monthOffset += 1 } } label: { Image(systemName: "chevron.backward.circle.fill") }
                    .accessibilityLabel(Text("Previous month"))
                Spacer()
                Text(monthStart.formatted(DuoDate.style.month(.wide).year())).font(.headline)
                Spacer()
                Button { withAnimation { monthOffset = max(0, monthOffset - 1) } } label: { Image(systemName: "chevron.forward.circle.fill") }
                    .disabled(monthOffset == 0)
                    .accessibilityLabel(Text("Next month"))
            }
            .font(.title2).foregroundStyle(.white)
            HStack(alignment: .top) {
                total("In", m.credits, "arrow.down.left")
                Spacer()
                total("Out", m.debits, "arrow.up.right")
            }
            HStack {
                Text("Balance of the month").font(.subheadline).opacity(0.85)
                Spacer()
                Text((m.credits >= m.debits ? "+" : "−") + DuoStyle.rials(abs(m.credits - m.debits)))
                    .font(.headline.monospacedDigit())
            }
            .padding(.top, 2)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(DuoStyle.brand, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: Color.accentColor.opacity(0.35), radius: 16, y: 8)
    }

    private func total(_ title: LocalizedStringKey, _ v: Int64, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).opacity(0.9)
            Text(DuoStyle.rials(v)).font(.title2.weight(.bold).monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1)
            Text("Rials").font(.caption).opacity(0.8)
        }
    }

    private func row(_ r: Row) -> some View {
        HStack(spacing: 12) {
            Image(systemName: r.txn.credit ? "arrow.down.left" : "arrow.up.right")
                .font(.headline)
                .foregroundStyle(r.txn.credit ? Color.green : Color.red)
                .frame(width: 36, height: 36)
                .background((r.txn.credit ? Color.green : Color.red).opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(r.sender).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(DuoDate.string(r.txn.date, date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text((r.txn.credit ? "+" : "−") + DuoStyle.rials(r.txn.amount))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(r.txn.credit ? Color.green : Color.primary)
                if let b = r.txn.balance {
                    Text(DuoStyle.rials(b)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}

// MARK: - Group text

/// One text to several people: sent one by one, each as its own SMS from the chosen SIM (no group MMS).
struct DuoGroupComposeView: View {
    @Environment(\.appModel) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var recipients: [String] = []
    @State private var entry = ""
    @State private var text = ""
    @State private var sub: Int?
    @State private var sending = false
    @State private var sent = 0
    @FocusState private var focus: Bool

    private var suggestions: [(name: String, number: String)] {
        let q = entry.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        var out: [(String, String)] = []
        for c in DuoPhoneBook.shared.merged(with: model.data.contacts) where out.count < 6 {
            for p in c.phones where SearchText.matches(q, names: [c.name], numbers: [p.n]) && !recipients.contains(p.n) {
                out.append((c.name, p.n)); break
            }
        }
        return out
    }

    var body: some View { WithPerceptionTracking { content } }

    private var content: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(recipients, id: \.self) { n in
                        HStack {
                            Avatar(name: model.displayName(n), photo: model.photo(for: n), size: 30)
                            Text(model.displayName(n))
                            Spacer()
                            Button { recipients.removeAll { $0 == n } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain)
                        }
                    }
                    HStack {
                        TextField("Name or number", text: $entry)
                            .focused($focus)
                            .textContentType(.telephoneNumber)
                            .onSubmit(addEntry)
                        Button("Add", action: addEntry).disabled(DialLink.dialable(entry) == nil)
                    }
                    ForEach(suggestions, id: \.number) { s in
                        Button { recipients.append(s.number); entry = "" } label: {
                            VStack(alignment: .leading) {
                                Text(s.name).foregroundStyle(.primary)
                                Text(s.number).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("To (\(recipients.count))")
                }
                Section("Message") {
                    TextEditor(text: $text).frame(minHeight: 120)
                }
                if let sims = model.status?.sims, sims.count > 1 {
                    Section("SIM") {
                        Picker("SIM", selection: $sub) {
                            Text("Phone's default").tag(Int?.none)
                            ForEach(sims) { s in Text(s.name).tag(Int?.some(s.sub)) }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                Section {
                    Button {
                        send()
                    } label: {
                        HStack {
                            Spacer()
                            if sending { ProgressView().tint(.white) }
                            Text(sending ? "Sending \(sent) of \(recipients.count)…" : "Send to \(recipients.count) people")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .foregroundStyle(.white)
                        .padding(.vertical, 12)
                        .background(DuoStyle.brand, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .disabled(recipients.isEmpty || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending
                              || !model.linkState.isConnected)
                } footer: {
                    Text("Each person gets their own text; they do not see each other.")
                }
            }
            .navigationTitle("Group text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func addEntry() {
        guard let n = DialLink.dialable(entry), !recipients.contains(n) else { return }
        recipients.append(n)
        entry = ""
    }

    private func send() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = recipients
        sending = true; sent = 0
        Task { @MainActor in
            for n in list {
                model.sendSms(to: n, body: body, sub: sub)
                sent += 1
                try? await Task.sleep(for: .milliseconds(700))   // the carrier takes them one after another
            }
            sending = false
            dismiss()
        }
    }
}

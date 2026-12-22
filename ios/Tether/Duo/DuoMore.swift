import Perception
import SwiftUI
import TetherCore
import UniformTypeIdentifiers

// MARK: - Search everything

struct DuoSearchView: View {
    @Environment(\.appModel) private var model
    @State private var q = ""

    var body: some View { WithPerceptionTracking { content } }

    private var query: String { q.trimmingCharacters(in: .whitespaces) }

    private var contacts: [Contact] {
        guard !query.isEmpty else { return [] }
        return DuoPhoneBook.shared.merged(with: model.data.contacts)
            .filter { SearchText.matches(query, names: [$0.name] + $0.emails, numbers: $0.phones.map(\.n)) }.prefix(8).map { $0 }
    }

    private var texts: [Sms] {
        guard query.count >= 2 else { return [] }
        return model.data.sms.filter { $0.id > 0 && MessageText.plain($0.body).localizedCaseInsensitiveContains(query) }
            .sorted { $0.date > $1.date }.prefix(15).map { $0 }
    }

    private var calls: [CallEntry] {
        guard !query.isEmpty else { return [] }
        return model.data.recents.filter {
            ($0.name ?? model.displayName($0.num)).localizedCaseInsensitiveContains(query) || $0.num.contains(query)
        }.prefix(8).map { $0 }
    }

    private var notes: [DuoNote] {
        guard !query.isEmpty else { return [] }
        return DuoNotes.shared.all.filter { $0.text.localizedCaseInsensitiveContains(query) }.prefix(8).map { $0 }
    }

    private var content: some View {
        List {
            if !contacts.isEmpty {
                Section("Contacts") {
                    ForEach(contacts) { c in
                        NavigationLink { ContactDetailView(contact: c) } label: {
                            HStack(spacing: 12) { Avatar(name: c.name, photo: c.photo, size: 32); Text(c.name) }
                        }
                    }
                }
            }
            if !texts.isEmpty {
                Section("Messages") {
                    ForEach(texts, id: \.id) { m in
                        Button { Router.shared.open(thread: m.thread) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.displayName(m.addr)).font(.subheadline.weight(.semibold))
                                Text(MessageText.plain(m.body)).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !calls.isEmpty {
                Section("Calls") {
                    ForEach(calls, id: \.id) { e in
                        Button { model.dial(e.num, sub: e.sub) } label: {
                            HStack {
                                Image(systemName: e.type == 3 ? "phone.arrow.down.left" : e.type == 2 ? "phone.arrow.up.right" : "phone.arrow.down.left")
                                    .foregroundStyle(e.type == 3 ? .red : .secondary)
                                Text(e.name ?? model.displayName(e.num))
                                Spacer()
                                Text(Date(timeIntervalSince1970: Double(e.date) / 1000).formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!model.linkState.isConnected)
                    }
                }
            }
            if !notes.isEmpty {
                Section("Call notes") {
                    ForEach(notes) { n in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.displayName(n.number)).font(.subheadline.weight(.semibold))
                            Text(n.text).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
            }
        }
        .overlay {
            if query.isEmpty { EmptyStateView("Search contacts, texts, calls and notes", systemImage: "magnifyingglass") }
            else if contacts.isEmpty && texts.isEmpty && calls.isEmpty && notes.isEmpty { EmptyStateView(searchText: query) }
        }
        .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search"))
        .navigationTitle("Search")
    }
}

// MARK: - Call notes

struct DuoNote: Codable, Identifiable, Equatable {
    var number: String
    var text: String
    var date: Date
    var id: String { PhoneNumber.matchKey(number) }
}

@MainActor @Perceptible
final class DuoNotes {
    static let shared = DuoNotes()
    private static let key = "duo.notes"
    private(set) var all: [DuoNote] = []

    init() {
        all = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([DuoNote].self, from: $0) } ?? []
    }

    func note(for number: String) -> DuoNote? {
        let k = PhoneNumber.matchKey(number)
        return k.isEmpty ? nil : all.first { $0.id == k }
    }

    func set(_ text: String, for number: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let k = PhoneNumber.matchKey(number)
        guard !k.isEmpty else { return }
        all.removeAll { $0.id == k }
        if !t.isEmpty { all.insert(DuoNote(number: number, text: t, date: Date()), at: 0) }
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.key)
    }
}

struct DuoNoteTarget: Identifiable { let id: String }

struct DuoNoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appModel) private var model
    let number: String
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text).frame(minHeight: 140)
                } header: {
                    Text(model.displayName(number))
                } footer: {
                    Text("Only on this iPhone. It shows under the call in Recents.")
                }
            }
            .navigationTitle("Call note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { DuoNotes.shared.set(text, for: number); dismiss() } }
            }
            .onAppear { text = DuoNotes.shared.note(for: number)?.text ?? "" }
        }
        .presentationDetents([.medium])
    }
}

struct DuoNotesListView: View {
    @Environment(\.appModel) private var model
    var body: some View {
        WithPerceptionTracking {
            List {
                ForEach(DuoNotes.shared.all) { n in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.displayName(n.number)).font(.headline)
                        Text(n.text).foregroundStyle(.secondary)
                        Text(n.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.tertiary)
                    }
                    .swipeActions { Button(role: .destructive) { DuoNotes.shared.set("", for: n.number) } label: { Label("Delete", systemImage: "trash") } }
                }
            }
            .overlay { if DuoNotes.shared.all.isEmpty { EmptyStateView("No call notes yet", systemImage: "note.text") } }
            .navigationTitle("Call notes")
        }
    }
}

// MARK: - Contact tags and duplicates

/// Tags the owner gives to contacts, kept on this iPhone by number. "VIP" also lets a text through outside work hours.
enum DuoTags {
    static let key = "duo.tags"
    static let presets = ["Family", "Work", "Customer", "Friend", "VIP"]

    static var map: [String: [String]] {
        get { (UserDefaults.standard.dictionary(forKey: key) as? [String: [String]]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func tags(for number: String) -> [String] { map[PhoneNumber.matchKey(number)] ?? [] }

    static func toggle(_ tag: String, for numbers: [String]) {
        var m = map
        let keys = numbers.map { PhoneNumber.matchKey($0) }.filter { !$0.isEmpty }
        let has = keys.contains { m[$0]?.contains(tag) == true }
        for k in keys {
            var t = m[k] ?? []
            if has { t.removeAll { $0 == tag } } else if !t.contains(tag) { t.append(tag) }
            m[k] = t.isEmpty ? nil : t
        }
        map = m
    }

    static func isVIP(address: String) -> Bool { tags(for: address).contains("VIP") }
}

/// The tag chips in a contact's page.
struct DuoTagEditor: View {
    let phones: [String]
    @State private var refresh = 0

    var body: some View {
        let current = Set(phones.flatMap { DuoTags.tags(for: $0) })
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DuoTags.presets, id: \.self) { t in
                    DuoChip(title: LocalizedStringKey(t), selected: current.contains(t)) {
                        DuoTags.toggle(t, for: phones); refresh += 1; DuoHaptics.tap()
                    }
                }
            }
        }
        .id(refresh)
    }
}

struct DuoTagsView: View {
    @Environment(\.appModel) private var model

    var body: some View { WithPerceptionTracking { content } }

    private var all: [Contact] { DuoPhoneBook.shared.merged(with: model.data.contacts) }

    /// Groups of two or more Android contacts with the same name or a shared number.
    private var duplicates: [[Contact]] {
        var byName: [String: [Contact]] = [:]
        var byNumber: [String: [Contact]] = [:]
        for c in model.data.contacts {
            byName[c.name.lowercased().trimmingCharacters(in: .whitespaces), default: []].append(c)
            for k in Set(c.phones.map { PhoneNumber.matchKey($0.n) }.filter { !$0.isEmpty }) { byNumber[k, default: []].append(c) }
        }
        var seen = Set<Int64>(), out: [[Contact]] = []
        for g in (Array(byName.values) + Array(byNumber.values)) where g.count > 1 {
            let ids = Set(g.map(\.id))
            if ids.isDisjoint(with: seen) { out.append(g); seen.formUnion(ids) }
        }
        return out
    }

    private var content: some View {
        List {
            ForEach(DuoTags.presets, id: \.self) { tag in
                let people = all.filter { c in c.phones.contains { DuoTags.tags(for: $0.n).contains(tag) } }
                Section {
                    ForEach(people) { c in
                        NavigationLink { ContactDetailView(contact: c) } label: {
                            HStack(spacing: 12) { Avatar(name: c.name, photo: c.photo, size: 30); Text(c.name) }
                        }
                    }
                    if people.isEmpty { Text("Nobody yet. Open a contact and tap the tag.").font(.footnote).foregroundStyle(.secondary) }
                } header: { Text(LocalizedStringKey(tag)) }
            }
            if !duplicates.isEmpty {
                Section {
                    ForEach(Array(duplicates.enumerated()), id: \.offset) { _, g in
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(g) { c in
                                NavigationLink { ContactDetailView(contact: c) } label: { Text(c.name) }
                            }
                        }
                    }
                } header: { Text("Possible duplicates") } footer: {
                    Text("Contacts with the same name or number. Open one to edit it, and delete the extra copy on the Android phone.")
                }
            }
        }
        .navigationTitle("Contact tags")
    }
}

// MARK: - Work hours

enum DuoWork {
    static let onKey = "duo.work.on", startKey = "duo.work.start", endKey = "duo.work.end", daysKey = "duo.work.days"
    static var on: Bool { UserDefaults.standard.bool(forKey: onKey) }
    static var start: Int { UserDefaults.standard.object(forKey: startKey) as? Int ?? 9 * 60 }
    static var end: Int { UserDefaults.standard.object(forKey: endKey) as? Int ?? 17 * 60 }
    /// Calendar weekdays (Sunday 1 … Saturday 7); Friday off by default.
    static var days: [Int] { UserDefaults.standard.array(forKey: daysKey) as? [Int] ?? [7, 1, 2, 3, 4, 5] }

    static func inside(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        guard days.contains(c.weekday ?? 0) else { return false }
        return start <= end ? (minutes >= start && minutes < end) : (minutes >= start || minutes < end)
    }

    /// Outside work hours only pinned conversations and VIPs notify.
    static func allows(address: String, at date: Date = Date()) -> Bool {
        guard on, !inside(date) else { return true }
        let k = PhoneNumber.matchKey(address)
        let pinned = Set(UserDefaults.standard.stringArray(forKey: "duo.inbox.pinned") ?? [])
        return pinned.contains(k.isEmpty ? address.lowercased() : k) || DuoTags.isVIP(address: address)
    }
}

struct DuoWorkView: View {
    @AppStorage(DuoWork.onKey) private var on = false
    @State private var start = Self.date(DuoWork.start)
    @State private var end = Self.date(DuoWork.end)
    @State private var days = Set(DuoWork.days)

    private static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }
    private static func minutes(_ d: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Work hours", isOn: $on)
            } footer: {
                Text("Outside these hours only pinned conversations and contacts tagged VIP notify you. Everything still arrives and waits in Messages.")
            }
            if on {
                Section {
                    DatePicker("From", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: $end, displayedComponents: .hourAndMinute)
                }
                Section("Days") {
                    ForEach(Calendar.current.orderedWeekdays, id: \.self) { d in
                        Toggle(Calendar.current.weekdaySymbols[d - 1], isOn: Binding(
                            get: { days.contains(d) }, set: { if $0 { days.insert(d) } else { days.remove(d) } }))
                    }
                }
            }
        }
        .navigationTitle("Work hours")
        .onChangeCompat(of: start) { UserDefaults.standard.set(Self.minutes($0), forKey: DuoWork.startKey) }
        .onChangeCompat(of: end) { UserDefaults.standard.set(Self.minutes($0), forKey: DuoWork.endKey) }
        .onChangeCompat(of: days) { UserDefaults.standard.set(Array($0), forKey: DuoWork.daysKey) }
    }
}

private extension Calendar {
    /// Weekday numbers starting at the calendar's first weekday.
    var orderedWeekdays: [Int] { (0..<7).map { (firstWeekday - 1 + $0) % 7 + 1 } }
}

// MARK: - Backup file

/// Everything Duo keeps on this iPhone by itself (themes, tags, notes, templates, codes, folders…), as one file.
/// Pairing and the messages are not in it: they live on the Android phone.
enum DuoBackup {
    static func data() -> Data? {
        let mine = UserDefaults.standard.dictionaryRepresentation().filter { $0.key.hasPrefix("duo.") }
        return try? PropertyListSerialization.data(fromPropertyList: mine, format: .xml, options: 0)
    }

    @discardableResult static func restore(_ data: Data) -> Int {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else { return 0 }
        var n = 0
        for (k, v) in plist where k.hasPrefix("duo.") { UserDefaults.standard.set(v, forKey: k); n += 1 }
        return n
    }

    static func fileURL() -> URL? {
        guard let d = data() else { return nil }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("Duo-backup.plist")
        return (try? d.write(to: u)) != nil ? u : nil
    }
}

struct DuoBackupView: View {
    @Environment(\.appModel) private var model
    @State private var importing = false
    @State private var url: URL?

    var body: some View {
        Form {
            Section {
                if let url { ShareLink(item: url) { Label("Save a backup file", systemImage: "square.and.arrow.up") } }
                Button { importing = true } label: { Label("Restore from a backup file", systemImage: "square.and.arrow.down") }
            } footer: {
                Text("Your colours, tags, call notes, message templates, USSD codes and folders. Keep the file in Files or iCloud Drive. Texts and calls stay on the Android phone.")
            }
        }
        .navigationTitle("Backup")
        .onAppear { url = DuoBackup.fileURL() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.propertyList, .data]) { result in
            guard case .success(let u) = result else { return }
            let ok = u.startAccessingSecurityScopedResource()
            defer { if ok { u.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: u), DuoBackup.restore(d) > 0 {
                model.flash(String(localized: "Restored. Close and open Duo again."))
            } else { model.flash(String(localized: "That is not a Duo backup")) }
        }
    }
}

// MARK: - Link card under a bubble

struct DuoLinkCard: View {
    let url: URL
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func first(in text: String) -> URL? {
        guard text.contains("http") || text.contains("www.") else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return detector?.matches(in: text, range: range).compactMap(\.url).first { $0.scheme == "http" || $0.scheme == "https" }
    }

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 10) {
                Image(systemName: "link").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(DuoStyle.brand, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.host ?? url.absoluteString).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(url.path.count > 1 ? url.path : String(localized: "Open the link")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: 270)
            .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

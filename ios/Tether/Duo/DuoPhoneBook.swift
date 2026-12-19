import Contacts
import Foundation
import Perception
import SwiftUI
import TetherCore

/// Duo: this iPhone's own contacts, read live (Contacts › "Show this iPhone's contacts", off by default). They add
/// names to Messages, Recents and calls and appear in the Contacts list after the Android phone's; a number the
/// Android phone already has keeps the Android phone's name. Nothing is copied anywhere: they only live in memory.
@MainActor @Perceptible
final class DuoPhoneBook {
    static let shared = DuoPhoneBook()
    private static let key = "duo.phonebook"

    /// The iPhone's contacts (negative ids, so they never clash with the Android phone's).
    private(set) var contacts: [Contact] = []
    private(set) var enabled = UserDefaults.standard.bool(forKey: DuoPhoneBook.key)

    func start() { if enabled { Task { await load(ask: false) } } }

    func setEnabled(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: DuoPhoneBook.key)
        if on { Task { await load(ask: true) } } else { contacts = []; AppModel.shared.duoReindex() }
    }

    func load(ask: Bool) async {
        if ask && CNContactStore.authorizationStatus(for: .contacts) == .notDetermined {
            guard (try? await CNContactStore().requestAccess(for: .contacts)) == true else { enabled = false; return }
        }
        let list = (try? await Task.detached { try ContactImport.readFromThisPhone() }.value) ?? []
        contacts = list.enumerated().map { i, c in Contact(id: -Int64(i + 1), name: c.name, phones: c.phones, emails: c.emails) }
        AppModel.shared.duoReindex()
    }

    /// The Android phone's contacts, then this iPhone's that the Android phone does not have, by name.
    func merged(with android: [Contact]) -> [Contact] {
        guard enabled, !contacts.isEmpty else { return android }
        let known = Set(android.flatMap(\.phones).map { PhoneNumber.matchKey($0.n) })
        let extra = contacts.filter { c in
            let keys = c.phones.map { PhoneNumber.matchKey($0.n) }.filter { !$0.isEmpty }
            return !(keys.isEmpty ? false : keys.allSatisfy(known.contains))
        }
        return (android + extra).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

import Foundation
import SwiftUI
import TetherCore

/// Duo: several SIM phones on one iPhone. Each paired Android phone is remembered (its public key, name and Bluetooth
/// identifier); one is linked at a time and the owner switches in the Link tab. Switching clears what was synced from
/// the previous phone and syncs the chosen one from the start.
struct DuoPhone: Codable, Identifiable, Equatable {
    var key: Data
    var name: String
    var peripheral: UUID?
    var id: Data { key }
}

enum DuoPhones {
    private static let listKey = "duo.phones"

    static func all() -> [DuoPhone] {
        guard let d = UserDefaults.standard.data(forKey: listKey) else { return [] }
        return (try? JSONDecoder().decode([DuoPhone].self, from: d)) ?? []
    }

    static func save(_ list: [DuoPhone]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: listKey)
    }

    /// Adds or renames a phone (pairing it again keeps one entry).
    static func remember(key: Data, name: String, peripheral: UUID? = nil) {
        var list = all()
        if let i = list.firstIndex(where: { $0.key == key }) {
            list[i].name = name
            if let peripheral { list[i].peripheral = peripheral }
        } else {
            list.append(DuoPhone(key: key, name: name, peripheral: peripheral))
        }
        save(list)
    }

    static func forget(key: Data) { save(all().filter { $0.key != key }) }

    /// A phone paired before this list existed is added once.
    static func seed(from identity: IdentityStore) {
        guard let k = identity.peerKey, !all().contains(where: { $0.key == k }) else { return }
        remember(key: k, name: identity.peerName ?? "Android", peripheral: identity.peripheralID)
    }
}

extension AppModel {
    /// The phone linked now (its key), if paired.
    var currentPhoneKey: Data? { identity.peerKey }

    /// Links to another remembered phone. Not during a call: the call would be cut.
    func switchPhone(to phone: DuoPhone) {
        guard phone.key != identity.peerKey else { return }
        guard callScreen == nil else { lastError = String(localized: "Finish the call before switching phones."); return }
        if let k = identity.peerKey { DuoPhones.remember(key: k, name: identity.peerName ?? "Android", peripheral: identity.peripheralID) }
        resetForSwitch()
        link.switchTo(peerKey: phone.key, name: phone.name, peripheralID: phone.peripheral)
    }
}

/// Link tab section: the SIM phones this iPhone is paired with.
struct DuoPhonesSection: View {
    @Environment(\.appModel) private var model
    let addPhone: () -> Void
    @State private var phones: [DuoPhone] = DuoPhones.all()
    @State private var confirmForget: DuoPhone?
    @State private var currentKey: Data?

    var body: some View {
        Section {
            ForEach(phones) { p in
                let current = p.key == currentKey
                Button {
                    model.switchPhone(to: p)
                    if model.callScreen == nil { currentKey = p.key }
                    phones = DuoPhones.all()
                } label: {
                    HStack {
                        Label(p.name, systemImage: "iphone.gen2")
                        Spacer()
                        if current { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                }
                .foregroundStyle(Color.primary)
                .swipeActions {
                    if !current { Button(String(localized: "Forget"), role: .destructive) { confirmForget = p } }
                }
            }
            Button { addPhone() } label: { Label("Add another SIM phone", systemImage: "plus.circle") }
                .accessibilityIdentifier("duo.addPhone")
        } header: {
            Text("SIM phones")
        } footer: {
            Text("Pair each Android phone once; tap one to link to it. Switching syncs that phone's texts, calls and contacts from the start.")
        }
        .onAppear { DuoPhones.seed(from: model.identity); phones = DuoPhones.all(); currentKey = model.currentPhoneKey }
        .confirmationDialog(String(localized: "Forget this phone?"), isPresented: Binding(get: { confirmForget != nil }, set: { if !$0 { confirmForget = nil } }),
                            titleVisibility: .visible) {
            Button(String(localized: "Forget"), role: .destructive) {
                if let p = confirmForget { DuoPhones.forget(key: p.key); phones = DuoPhones.all() }
            }
        } message: {
            Text("To link to it again, scan its pairing code.")
        }
    }
}

import Foundation
import SwiftUI
import TetherCore
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Duo: keeps the widget and the Live Activity in step with the Android phone's status.
@MainActor enum DuoLive {
    static let activityKey = "duo.liveActivity"
    private static var last: DuoPhoneSnapshot?
    private static var lastReload = Date.distantPast

    /// The owner's switch for the Lock Screen Live Activity (off by default).
    static var activityOn: Bool { UserDefaults.standard.bool(forKey: activityKey) }

    static func snapshot(_ st: StatusBody, linked: Bool) -> DuoPhoneSnapshot {
        DuoPhoneSnapshot(device: st.device, battery: st.battery, charging: st.charging, linked: linked,
                         sims: st.sims.map { .init(name: $0.name, signal: max(0, min(4, $0.signal)), net: $0.net, balance: DuoBalance.text(sub: $0.sub)) }, updated: Date(),
                         unread: AppModel.shared.unreadTotal)
    }

    /// Called on every status and link change.
    static func update(status: StatusBody?, linked: Bool) {
        DuoWatchLink.shared.changed()   // the Apple Watch app
        guard let status else { return }
        let s = snapshot(status, linked: linked)
        let previous = last
        // Same content as last time: nothing to redraw (the status arrives every few seconds).
        if let l = previous, l.battery == s.battery, l.charging == s.charging, l.linked == s.linked, l.sims == s.sims, l.device == s.device, l.unread == s.unread {
            return
        }
        last = s
        DuoShared.save(s)
        if Date().timeIntervalSince(lastReload) > 60 || previous?.linked != linked {
            lastReload = Date()
            WidgetCenter.shared.reloadTimelines(ofKind: DuoShared.widgetKind)
        }
        if #available(iOS 16.2, *) { updateActivity(s) }
    }

    #if canImport(ActivityKit)
    @available(iOS 16.2, *)
    private static func updateActivity(_ s: DuoPhoneSnapshot) {
        let state = DuoActivityAttributes.ContentState(battery: s.battery, charging: s.charging, linked: s.linked, sims: s.sims)
        let running = Activity<DuoActivityAttributes>.activities
        guard activityOn, ActivityAuthorizationInfo().areActivitiesEnabled else {
            for a in running { Task { await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(15 * 60))
        if let a = running.first {
            Task { await a.update(content) }
        } else {
            _ = try? Activity.request(attributes: DuoActivityAttributes(device: s.device), content: content, pushType: nil)
        }
    }
    #endif

    /// The switch was changed: start or end the Live Activity now.
    static func activitySwitched(status: StatusBody?, linked: Bool) {
        last = nil
        if !activityOn, #available(iOS 16.2, *) {
            for a in Activity<DuoActivityAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        }
        update(status: status, linked: linked)
    }
}

/// Link tab section: the Lock Screen Live Activity and a pointer to the widget.
struct DuoWidgetSection: View {
    @Environment(\.appModel) private var model
    @AppStorage(DuoLive.activityKey) private var activity = false

    var body: some View {
        Section {
            if #available(iOS 16.2, *) {
                Toggle(isOn: Binding(get: { activity }, set: { on in
                    activity = on
                    DuoLive.activitySwitched(status: model.status, linked: model.linkState.isConnected)
                })) { Label("Android phone on the Lock Screen", systemImage: "rectangle.badge.checkmark") }
                .accessibilityIdentifier("duo.liveActivity")
            }
        } header: {
            Text("Widget and Lock Screen")
        } footer: {
            Text("Shows the Android phone's battery and signal on the Lock Screen and in the Dynamic Island. Add the Duo widget from the Home Screen's edit mode as well.")
        }
    }
}

import LocalAuthentication
import SwiftUI

// Duo additions: the app lock (Face ID / Touch ID / passcode) and Jalali dates with Persian digits.

/// Dates the way the owner reads them: the Persian (Jalali) calendar when the switch is on (on by default when the app
/// runs in Persian), Persian digits when the app runs in Persian.
enum DuoDate {
    static let jalaliKey = "duo.jalali"

    static var appLanguage: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// On unless the owner switched it off; the default follows the app language (Persian: on).
    static var jalali: Bool {
        UserDefaults.standard.object(forKey: jalaliKey) as? Bool ?? (appLanguage == "fa")
    }

    static var locale: Locale {
        appLanguage == "fa" ? Locale(identifier: jalali ? "fa_IR@calendar=persian" : "fa_IR") : Locale.autoupdatingCurrent
    }

    static var calendar: Calendar {
        var c = jalali ? Calendar(identifier: .persian) : Calendar.autoupdatingCurrent
        c.locale = locale
        return c
    }

    /// A format style in the owner's calendar and digits; add fields with `.day()`, `.month(...)` and so on.
    static var style: Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: calendar) }

    static func string(_ d: Date, date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        d.formatted(Date.FormatStyle(date: date, time: time, locale: locale, calendar: calendar))
    }

    static func time(_ d: Date) -> String { string(d, date: .omitted, time: .shortened) }
    static func weekday(_ d: Date) -> String { d.formatted(style.weekday(.abbreviated)) }
    static func dayMonth(_ d: Date) -> String { d.formatted(style.day().month(.abbreviated)) }
    static func dayMonthYear(_ d: Date) -> String { d.formatted(style.day().month(.abbreviated).year()) }

    /// "۰۳:۲۵" for a call length in Persian, "03:25" otherwise.
    static func duration(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond).locale(locale))
    }
}

/// The app lock: when on, Duo asks for Face ID (or Touch ID, or the iPhone passcode) each time it comes back to the
/// screen, and hides its content in the app switcher. Ringing calls keep working: CallKit's own screen is not covered.
@MainActor final class AppLock: ObservableObject {
    static let shared = AppLock()
    static let enabledKey = "duo.appLock"

    @Published private(set) var locked: Bool
    @Published var covered = false
    private var authenticating = false

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    private init() { locked = UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// Whether this iPhone can check its owner at all (biometrics or at least a passcode).
    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    /// "Face ID", "Touch ID" or "Passcode", for the switch's label.
    static var methodName: String {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch c.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return String(localized: "Passcode")
        }
    }

    func sceneChanged(active: Bool, background: Bool) {
        guard enabled else { locked = false; covered = false; return }
        if background { locked = true }
        covered = !active
        if active && locked { unlock() }
    }

    func unlock() {
        guard enabled, locked, !authenticating else { return }
        authenticating = true
        let c = LAContext()
        c.localizedFallbackTitle = String(localized: "Use Passcode")
        c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Unlock Duo")) { ok, _ in
            Task { @MainActor in
                self.authenticating = false
                if ok { self.locked = false }
            }
        }
    }

    /// Turning the lock on asks once, so nobody locks the owner out with a face the iPhone does not know.
    func setEnabled(_ on: Bool, done: @escaping (Bool) -> Void) {
        guard on else {
            UserDefaults.standard.set(false, forKey: Self.enabledKey); locked = false; done(false); return
        }
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Turn on the app lock")) { ok, _ in
            Task { @MainActor in
                UserDefaults.standard.set(ok, forKey: Self.enabledKey)
                done(ok)
            }
        }
    }
}

/// Covers the app while it is locked (and in the app switcher while the lock is on).
struct AppLockCover: ViewModifier {
    @ObservedObject var lock = AppLock.shared

    func body(content: Content) -> some View {
        content.overlay {
            if lock.locked || lock.covered {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.14, green: 0.10, blue: 0.31), Color(red: 0.05, green: 0.04, blue: 0.11)],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                    VStack(spacing: 18) {
                        Image(systemName: "lock.fill").font(.system(size: 44, weight: .semibold)).foregroundStyle(.white)
                        Text("Duo is locked").font(.title3.weight(.semibold)).foregroundStyle(.white)
                        if lock.locked && !lock.covered {
                            Button { lock.unlock() } label: {
                                Label("Unlock", systemImage: "faceid").padding(.horizontal, 22).padding(.vertical, 10)
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("duo.unlock")
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }
}

/// Link tab section: the app lock and the calendar.
struct DuoPrivacySection: View {
    @AppStorage(AppLock.enabledKey) private var lockOn = false
    @AppStorage(DuoDate.jalaliKey) private var jalali = DuoDate.appLanguage == "fa"

    var body: some View {
        Section {
            if AppLock.available {
                Toggle(isOn: Binding(get: { lockOn }, set: { on in AppLock.shared.setEnabled(on) { lockOn = $0 } })) {
                    Label(String(localized: "Lock with \(AppLock.methodName)"), systemImage: "lock")
                }
                .accessibilityIdentifier("duo.appLock")
            }
            Toggle(isOn: $jalali) { Label("Jalali (Persian) calendar", systemImage: "calendar") }
                .accessibilityIdentifier("duo.jalali")
        } header: {
            Text("Privacy and dates")
        } footer: {
            Text("With the lock on, Duo asks for your face, fingerprint or passcode each time you open it; calls still ring on the lock screen.")
        }
    }
}

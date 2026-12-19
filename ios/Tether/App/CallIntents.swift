import AppIntents
import TetherCore

/// "Call with <app>" for Shortcuts and Siri (App Intents need no entitlement). The number may be any text: a
/// Shortcut that receives text or a contact from the Share Sheet passes it here and the first phone number is used.
struct CallNumberIntent: AppIntent {
    static let title: LocalizedStringResource = "Call a Number"
    static let description = IntentDescription("Calls a number through the Android phone.")
    static let openAppWhenRun = true

    @Parameter(title: "Number", requestValueDialog: "Which number?")
    var number: String

    static var parameterSummary: some ParameterSummary { Summary("Call \(\.$number)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let n = DialLink.number(fromLink: number) ?? DialLink.findNumber(in: number) ?? DialLink.dialable(number) else {
            throw $number.needsValueError("That is not a phone number. Which number?")
        }
        // Run by the owner from Shortcuts or Siri: dial at once when linked, otherwise the app asks.
        Router.shared.callNow(n)
        return .result()
    }
}

/// Duo: waits a few seconds for the link (a Shortcut may start the app in the background).
@MainActor func duoLinked() async -> Bool {
    for _ in 0..<16 {
        if AppModel.shared.linkState.isConnected { return true }
        try? await Task.sleep(for: .milliseconds(500))
    }
    return AppModel.shared.linkState.isConnected
}

/// Duo: "Send a text with Duo" for Shortcuts automations and Siri.
struct SendTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Send a Text"
    static let description = IntentDescription("Sends an SMS from the Android phone's SIM.")
    static let openAppWhenRun = false

    @Parameter(title: "Number", requestValueDialog: "To which number?")
    var number: String
    @Parameter(title: "Message", requestValueDialog: "What should it say?")
    var message: String

    static var parameterSummary: some ParameterSummary { Summary("Send \(\.$message) to \(\.$number)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let n = DialLink.findNumber(in: number) ?? DialLink.dialable(number) else {
            throw $number.needsValueError("That is not a phone number. To which number?")
        }
        let body = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { throw $message.needsValueError("What should it say?") }
        guard await duoLinked() else { return .result(dialog: "The Android phone is not linked. Open Duo and try again.") }
        AppModel.shared.sendSms(to: n, body: body, sub: nil)
        return .result(dialog: "Sent.")
    }
}

/// Duo: rings the Android phone loudly (Find phone).
struct FindPhoneIntent: AppIntent {
    static let title: LocalizedStringResource = "Ring My Android Phone"
    static let description = IntentDescription("Rings the Android phone loudly for up to 30 seconds, even on silent.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard await duoLinked() else { return .result(dialog: "The Android phone is not linked. Open Duo and try again.") }
        guard AppModel.shared.status?.tools?.find == true else { return .result(dialog: "This Android phone cannot ring from here.") }
        AppModel.shared.setFinding(true)
        return .result(dialog: "Ringing your Android phone.")
    }
}

struct TetherShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CallNumberIntent(),
                    phrases: ["Call with \(.applicationName)", "Call a number with \(.applicationName)"],
                    shortTitle: "Call a Number", systemImageName: "phone")
        AppShortcut(intent: SendTextIntent(),
                    phrases: ["Send a text with \(.applicationName)", "Text with \(.applicationName)"],
                    shortTitle: "Send a Text", systemImageName: "message")
        AppShortcut(intent: FindPhoneIntent(),
                    phrases: ["Ring my Android phone with \(.applicationName)", "Find my phone with \(.applicationName)"],
                    shortTitle: "Ring My Android Phone", systemImageName: "bell.and.waves.left.and.right")
        AppShortcut(intent: SetRingerIntent(mode: .silent),
                    phrases: ["Silence my Android phone with \(.applicationName)"],
                    shortTitle: "Silence Android Phone", systemImageName: "bell.slash")
        AppShortcut(intent: SetRingerIntent(mode: .normal),
                    phrases: ["Make my Android phone ring with \(.applicationName)"],
                    shortTitle: "Android Phone Rings", systemImageName: "bell")
    }
}

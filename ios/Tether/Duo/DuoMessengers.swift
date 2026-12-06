import Foundation
import TetherCore
import UserNotifications

/// Duo: messenger notifications from the Android phone (Bale, Eitaa, Rubika, Telegram…), extension
/// `x.com.hesamnejati.notify/1` (android/app/.../duo/MessengerNotify.kt). Each one becomes a notification here with
/// a Reply that the Android phone sends through the messenger's own reply action.
final class MessengerNotifyExtension: TetherExtension {
    struct Note: Codable { var key: String; var app: String?; var appName: String?; var title: String?; var text: String?
                           var time: Int64?; var reply: Bool? }
    struct Gone: Codable { var key: String }
    struct Reply: Codable { var key: String; var text: String }
    struct Answer: Codable { var ok: Bool?; var why: String? }

    static let ID = "x.com.hesamnejati.notify"
    static let category = "DUO_MESSENGER"
    static let categoryNoReply = "DUO_MESSENGER_NOREPLY"
    static let replyAction = "DUO_MESSENGER_REPLY"

    let id = MessengerNotifyExtension.ID
    var types: Set<String> { [id, id + ".gone", id + ".reply"] }
    private weak var model: AppModel?
    private var pending: [Int: String] = [:]

    init(model: AppModel) { self.model = model }

    func received(_ message: ExtensionMessage, on session: ExtensionSession) throws {
        if let re = message.re {
            guard let key = pending.removeValue(forKey: re) else { return }
            let ok = message.t != MsgType.error && ((try? message.body(Answer.self))?.ok ?? false)
            if !ok { Self.notifyFailed(key: key) }
            return
        }
        switch message.t {
        case id: show(try message.body(Note.self))
        case id + ".gone":
            let key = try message.body(Gone.self).key
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.requestId(key)])
        default: break
        }
    }

    static func requestId(_ key: String) -> String { "duo-msg-" + key }

    private func show(_ n: Note) {
        let c = UNMutableNotificationContent()
        let appName = n.appName ?? n.app ?? ""
        c.title = (n.title?.isEmpty == false ? n.title! : appName)
        c.subtitle = appName
        c.body = n.text ?? ""
        c.sound = .default
        c.threadIdentifier = "duo-msg-" + (n.app ?? "")
        c.categoryIdentifier = n.reply == true ? Self.category : Self.categoryNoReply
        c.userInfo = ["duoKey": n.key]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.requestId(n.key), content: c, trigger: nil))
    }

    /// Sends a reply typed in a notification; false when the Android phone is not linked or does not speak this.
    @discardableResult func reply(key: String, text: String) -> Bool {
        guard let s = model?.extensions.session(for: self),
              let rid = s.request(id + ".reply", Reply(key: key, text: text)) else {
            Self.notifyFailed(key: key); return false
        }
        pending[rid] = key
        return true
    }

    static func notifyFailed(key: String) {
        let c = UNMutableNotificationContent()
        c.title = String(localized: "Reply not sent")
        c.body = String(localized: "Open the messenger on the Android phone, or try again when it is linked.")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: requestId(key) + "-failed", content: c, trigger: nil))
    }

    /// The categories Notifications.setUp adds next to the SMS ones.
    static var categories: [UNNotificationCategory] {
        let reply = UNTextInputNotificationAction(identifier: replyAction, title: String(localized: "Reply"), options: [],
                                                  textInputButtonTitle: String(localized: "Send"),
                                                  textInputPlaceholder: String(localized: "Message"))
        return [UNNotificationCategory(identifier: category, actions: [reply], intentIdentifiers: []),
                UNNotificationCategory(identifier: categoryNoReply, actions: [], intentIdentifiers: [])]
    }
}

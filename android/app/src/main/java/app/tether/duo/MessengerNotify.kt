package app.tether.duo

import android.app.Notification
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import app.tether.core.Message
import app.tether.core.ext.ExtensionHost
import app.tether.core.ext.ExtensionSession
import app.tether.core.ext.TetherExtension
import org.json.JSONObject
import java.util.concurrent.ConcurrentHashMap

/**
 * Duo: notifications of messenger apps on this phone (Bale, Eitaa, Rubika, Telegram, WhatsApp…) shown on the paired
 * devices, with a reply that goes back through the messenger's own reply action.
 *
 * Extension `x.com.hesamnejati.notify/1`:
 * | type | direction | body |
 * | `x.com.hesamnejati.notify` | phone → client | {key, app, appName, title, text, time, reply} |
 * | `x.com.hesamnejati.notify.gone` | phone → client | {key} (read or dismissed on this phone) |
 * | `x.com.hesamnejati.notify.reply` with id | client → phone | {key, text}; answered {ok} or error |
 */
object Messengers {
    /** Package → name of the messengers offered in the list (the owner turns each on). */
    val KNOWN: Map<String, String> = linkedMapOf(
        "ir.nasim" to "Bale",
        "ir.eitaa.messenger" to "Eitaa",
        "app.rbmain.a" to "Rubika",
        "mobi.mmdt.ottplus" to "Soroush+",
        "ir.medu.shad" to "Shad",
        "net.iGap" to "iGap",
        "org.telegram.messenger" to "Telegram",
        "org.telegram.messenger.web" to "Telegram",
        "org.thunderdog.challegram" to "Telegram X",
        "com.whatsapp" to "WhatsApp",
        "com.whatsapp.w4b" to "WhatsApp Business",
        "com.instagram.android" to "Instagram",
        "com.google.android.gm" to "Gmail",
    )

    private const val PREFS = "duo_messengers"
    fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    fun isOn(ctx: Context, pkg: String) = prefs(ctx).getBoolean("on.$pkg", false)
    fun setOn(ctx: Context, pkg: String, on: Boolean) = prefs(ctx).edit().putBoolean("on.$pkg", on).apply()
    fun anyOn(ctx: Context) = KNOWN.keys.any { isOn(ctx, it) }

    /** Whether the owner gave Duo notification access (Settings › Notifications › Device & app notifications). */
    fun accessGranted(ctx: Context): Boolean =
        android.provider.Settings.Secure.getString(ctx.contentResolver, "enabled_notification_listeners")
            ?.contains(ctx.packageName) == true

    const val MAX_TEXT = 600
}

/** One forwarded notification and how to answer it. */
class ForwardedNote(val key: String, val pkg: String, val title: String, val text: String, val time: Long,
                    val reply: Notification.Action?) {
    fun json(appName: String): JSONObject = JSONObject().put("key", key).put("app", pkg).put("appName", appName)
        .put("title", title).put("text", text).put("time", time).put("reply", reply != null)
}

class NotifyExtension(private val ctx: Context) : TetherExtension {
    override val id = ID
    override val types = setOf(ID, GONE, REPLY)
    private var host: ExtensionHost? = null
    private val notes = ConcurrentHashMap<String, ForwardedNote>()

    /** Test hook: fires a reply action (default: the messenger's own PendingIntent with the RemoteInput filled). */
    internal var fire: (Notification.Action, String) -> Unit = { action, text ->
        val inputs = action.remoteInputs ?: emptyArray()
        val intent = Intent()
        val results = Bundle().apply { inputs.forEach { putCharSequence(it.resultKey, text) } }
        RemoteInput.addResultsToIntent(inputs, intent, results)
        action.actionIntent.send(ctx, 0, intent)
    }

    override fun start(host: ExtensionHost) { this.host = host; instance = this }
    override fun stop() { host = null; if (instance === this) instance = null }

    fun posted(n: ForwardedNote) {
        val before = notes.put(n.key, n)
        // Messengers re-post the same notification on small changes: alert the clients only for new content.
        if (before != null && before.title == n.title && before.text == n.text) return
        while (notes.size > 200) notes.keys.firstOrNull()?.let(notes::remove)
        val body = n.json(Messengers.KNOWN[n.pkg] ?: n.pkg)
        host?.sessions()?.forEach { it.send(ID, body) }
    }

    fun removed(key: String) {
        if (notes.remove(key) != null) host?.sessions()?.forEach { it.send(GONE, JSONObject().put("key", key)) }
    }

    override fun onMessage(session: ExtensionSession, message: Message) {
        if (message.t != REPLY || message.id == null) return
        val key = message.b.optString("key"); val text = message.b.optString("text").trim()
        val action = notes[key]?.reply
        if (action == null || text.isEmpty()) {
            session.reply(message, JSONObject().put("ok", false).put("why", if (action == null) "gone" else "empty"))
            return
        }
        try {
            fire(action, text)
            session.reply(message, JSONObject().put("ok", true))
        } catch (e: PendingIntent.CanceledException) {
            notes.remove(key)
            session.reply(message, JSONObject().put("ok", false).put("why", "gone"))
        }
    }

    override fun status(): JSONObject? = JSONObject().put("on", Messengers.anyOn(ctx) && Messengers.accessGranted(ctx))

    companion object {
        const val ID = "x.com.hesamnejati.notify"
        const val GONE = "$ID.gone"
        const val REPLY = "$ID.reply"
        @Volatile var instance: NotifyExtension? = null

        /** What to forward from a posted notification, or null (not a turned-on messenger, a summary, ongoing…). */
        fun parse(ctx: Context, sbn: StatusBarNotification): ForwardedNote? {
            if (!Messengers.isOn(ctx, sbn.packageName)) return null
            val n = sbn.notification
            if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0 || n.flags and Notification.FLAG_ONGOING_EVENT != 0) return null
            val ex = n.extras
            val conv = ex.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.toString()
            val title = conv ?: ex.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
            // Messaging style: the newest message, with its sender in a group.
            val msgs = ex.getParcelableArray(Notification.EXTRA_MESSAGES)
            val last = msgs?.lastOrNull() as? Bundle
            val text = if (last != null) {
                val sender = last.getCharSequence("sender")?.toString()
                val t = last.getCharSequence("text")?.toString() ?: ""
                if (conv != null && !sender.isNullOrBlank()) "$sender: $t" else t
            } else (ex.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: ex.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
            if (title.isBlank() && text.isBlank()) return null
            val reply = n.actions?.firstOrNull { a -> a.remoteInputs?.any { it.allowFreeFormInput } == true }
            return ForwardedNote(sbn.key, sbn.packageName, title.take(120), text.take(Messengers.MAX_TEXT), sbn.postTime, reply)
        }
    }
}

/** Android hands the posted notifications to Duo here once the owner gave it notification access. */
class DuoNotificationListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val ext = NotifyExtension.instance ?: return
        try { NotifyExtension.parse(this, sbn)?.let(ext::posted) }
        catch (t: Throwable) { Log.w("Tether", "messenger notification skipped: ${t.javaClass.simpleName}") }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        NotifyExtension.instance?.removed(sbn.key)
    }
}

package app.tether.client.duo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import app.tether.client.R
import app.tether.core.Message
import app.tether.core.ext.ExtensionHost
import app.tether.core.ext.ExtensionSession
import app.tether.core.ext.TetherExtension
import org.json.JSONObject

/**
 * Duo: messenger notifications from the SIM phone (`x.com.hesamnejati.notify/1`, see the phone's MessengerNotify.kt),
 * shown here with a Reply that the SIM phone sends through the messenger's own reply action.
 */
class NotifyClientExtension(private val ctx: Context) : TetherExtension {
    override val id = ID
    override val types = setOf(ID, GONE, REPLY)
    private var host: ExtensionHost? = null
    private val nm get() = ctx.getSystemService(NotificationManager::class.java)
    /** Request id → notification key, to say whether a reply went out. */
    private val pending = HashMap<Int, String>()
    private val texts = HashMap<String, String>()

    override fun start(host: ExtensionHost) {
        this.host = host; instance = this
        nm.createNotificationChannel(NotificationChannel(CHANNEL, ctx.getString(R.string.duo_notify_channel), NotificationManager.IMPORTANCE_HIGH))
    }

    override fun stop() { host = null; if (instance === this) instance = null }

    override fun onMessage(session: ExtensionSession, message: Message) {
        when (message.t) {
            ID -> show(message.b)
            GONE -> message.b.optString("key").takeIf { it.isNotEmpty() }?.let { nm.cancel(TAG, it.hashCode()) }
            REPLY -> if (message.re != null) {
                val key = synchronized(pending) { pending.remove(message.re) } ?: return
                if (!message.b.optBoolean("ok")) failed(key)
            }
            app.tether.core.T.ERROR -> message.re?.let { re -> synchronized(pending) { pending.remove(re) }?.let(::failed) }
        }
    }

    private fun show(b: JSONObject) {
        val key = b.optString("key").takeIf { it.isNotEmpty() } ?: return
        val title = b.optString("title"); val text = b.optString("text"); val appName = b.optString("appName")
        texts[key] = text
        val n = Notification.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_tether)
            .setContentTitle(title.ifBlank { appName })
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setSubText(appName)
            .setWhen(b.optLong("time", System.currentTimeMillis())).setShowWhen(true)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setGroup("duo.notify.${b.optString("app")}")
            .setAutoCancel(true)
        if (b.optBoolean("reply")) {
            val pi = PendingIntent.getBroadcast(ctx, key.hashCode(),
                Intent(ctx, NotifyReplyReceiver::class.java).setAction(ACTION).putExtra(EXTRA_KEY, key).putExtra(EXTRA_TITLE, title),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE)
            n.addAction(Notification.Action.Builder(null, ctx.getString(R.string.reply), pi)
                .addRemoteInput(RemoteInput.Builder(KEY_TEXT).setLabel(ctx.getString(R.string.reply)).build()).build())
        }
        nm.notify(TAG, key.hashCode(), n.build())
    }

    /** Sends a reply to the SIM phone; false when no SIM phone that speaks this is linked. */
    fun reply(key: String, text: String): Boolean {
        val s = host?.sessions()?.firstOrNull() ?: return false
        val id = s.request(REPLY, JSONObject().put("key", key).put("text", text)) ?: return false
        synchronized(pending) { pending[id] = key }
        nm.cancel(TAG, key.hashCode())
        return true
    }

    private fun failed(key: String) {
        nm.notify(TAG, key.hashCode(), Notification.Builder(ctx, CHANNEL).setSmallIcon(R.drawable.ic_tether)
            .setContentTitle(ctx.getString(R.string.duo_notify_reply_failed)).setContentText(texts[key] ?: "").build())
    }

    companion object {
        const val ID = "x.com.hesamnejati.notify"
        const val GONE = "$ID.gone"
        const val REPLY = "$ID.reply"
        const val CHANNEL = "duo_messengers"
        const val TAG = "duo.notify"
        const val ACTION = "app.tether.client.duo.REPLY"
        const val EXTRA_KEY = "key"; const val EXTRA_TITLE = "title"; const val KEY_TEXT = "text"
        @Volatile var instance: NotifyClientExtension? = null
    }
}

class NotifyReplyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val text = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(NotifyClientExtension.KEY_TEXT)?.toString()?.trim()
        val key = intent.getStringExtra(NotifyClientExtension.EXTRA_KEY)
        if (text.isNullOrEmpty() || key == null) return
        // Extension messages go out on the main thread, like the rest of the client's link traffic.
        Handler(Looper.getMainLooper()).post {
            if (NotifyClientExtension.instance?.reply(key, text) != true) {
                context.getSystemService(NotificationManager::class.java).notify(NotifyClientExtension.TAG, key.hashCode(),
                    Notification.Builder(context, NotifyClientExtension.CHANNEL).setSmallIcon(R.drawable.ic_tether)
                        .setContentTitle(context.getString(R.string.duo_notify_reply_failed)).setContentText(text).build())
            }
        }
    }
}

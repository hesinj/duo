package app.tether.duo

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.provider.CallLog
import android.util.Log
import app.tether.TetherApp
import app.tether.core.CallEntry
import app.tether.core.Message
import app.tether.core.Sms
import app.tether.core.ext.ExtensionHost
import app.tether.core.ext.ExtensionSession
import app.tether.core.ext.TetherExtension
import app.tether.core.numberKey
import org.json.JSONArray
import org.json.JSONObject

/**
 * Duo: auto-reply ("I'm driving, I'll call back") and suspected nuisance callers, both on the SIM phone so every paired
 * device follows them. The decisions are pure ([AutoReply], [SpamCalls]) and unit tested; [DuoAssist] keeps the state.
 */
object AutoReply {
    /** One reply per number within this long: a second call or text from them is not answered again. */
    const val ONCE_PER_MS = 2 * 60 * 60_000L

    data class Settings(val on: Boolean = false, val text: String = "", val calls: Boolean = true, val sms: Boolean = true,
                        val contactsOnly: Boolean = false)

    /** Iranian mobile numbers (09…, +989…, 989…) and other numbers of a phone's length; never short codes or senders with letters. */
    fun canTakeText(number: String): Boolean {
        if (number.any { it.isLetter() }) return false
        val d = digits(number)
        if (Regex("^(0|98|0098)?9\\d{9}$").matches(d)) return true
        return d.length >= 10 && !SpamCalls.isServiceNumber(d)
    }

    /** Whether to answer [number] now. [known]: in the contacts. [lastAt]: when it was last answered, or null. */
    fun shouldReply(s: Settings, number: String, known: Boolean, lastAt: Long?, now: Long, isCall: Boolean): Boolean {
        if (!s.on || s.text.isBlank()) return false
        if (isCall && !s.calls || !isCall && !s.sms) return false
        if (s.contactsOnly && !known) return false
        if (!canTakeText(number)) return false
        return lastAt == null || now - lastAt !in 0 until ONCE_PER_MS
    }
}

/** The number's digits, Persian and Arabic digits as ASCII; a leading + is dropped. */
fun digits(s: String): String = s.map { c -> if (c in '۰'..'۹') '0' + (c - '۰') else if (c in '٠'..'٩') '0' + (c - '٠') else c }
    .filter { it in '0'..'9' }.joinToString("")

object SpamCalls {
    const val WINDOW_MS = 7 * 24 * 60 * 60_000L
    /** Missed or declined calls from one unknown number within [WINDOW_MS] that make it a suspected nuisance caller. */
    const val THRESHOLD = 3

    /** Advertising and service senders (1000…, 2000…, 3000…, 5000…, 9810…, 9820…, 9830…): not people. [d]: digits only. */
    fun isServiceNumber(d: String): Boolean = Regex("^(98)?(1000|2000|3000|5000|9810|9820|9830)\\d{2,8}$").matches(d)

    /** Suspected when unknown and missed or declined at least [THRESHOLD] times in the last week. */
    fun suspected(times: List<Long>, now: Long): Boolean = times.count { now - it in 0..WINDOW_MS } >= THRESHOLD
}

/** The state of both features, in their own preferences file. */
class DuoAssist(private val app: TetherApp) {
    private val p = app.getSharedPreferences("duo_assist", Context.MODE_PRIVATE)
    private val replied = HashMap<String, Long>()

    /** Test hooks. */
    internal var lookup: (String) -> Boolean = { app.duoRules.isKnown(it) }
    internal var sendSms: (String, String, Int?) -> Unit = { to, body, sub ->
        app.sms.send(to, body, sub, (System.currentTimeMillis() and 0x7fffffff).toInt())?.let { Log.w(TAG, "auto-reply not sent: $it") }
    }
    internal var clock: () -> Long = System::currentTimeMillis
    /** Called when the state the clients show changed (the extension pushes a status). */
    @Volatile var onChange: (() -> Unit)? = null

    var autoReply: AutoReply.Settings
        get() = AutoReply.Settings(p.getBoolean("ar.on", false), p.getString("ar.text", null) ?: "",
            p.getBoolean("ar.calls", true), p.getBoolean("ar.sms", true), p.getBoolean("ar.contacts", false))
        set(v) {
            p.edit().putBoolean("ar.on", v.on).putString("ar.text", v.text).putBoolean("ar.calls", v.calls)
                .putBoolean("ar.sms", v.sms).putBoolean("ar.contacts", v.contactsOnly).apply()
            onChange?.invoke()
        }

    /** A new text on this phone: answer it when auto-reply is on. */
    fun onSms(s: Sms) {
        if (s.box != 1) return
        maybeReply(s.addr, s.sub, isCall = false)
    }

    /** The call log changed: count missed / declined calls of unknown numbers and answer missed calls. */
    fun onCallLog() {
        var last = p.getLong("lastCall", -1)
        if (last < 0) { last = app.callLog.since(0, 1).lastOrNull()?.id ?: 0; p.edit().putLong("lastCall", last).apply(); return }
        val news = app.callLog.since(last, 100)
        if (news.isEmpty()) return
        p.edit().putLong("lastCall", news.maxOf { it.id }).apply()
        for (c in news) onCall(c)
    }

    internal fun onCall(c: CallEntry) {
        val missed = c.type == CallLog.Calls.MISSED_TYPE
        val declined = c.type == CallLog.Calls.REJECTED_TYPE || c.type == CallLog.Calls.BLOCKED_TYPE
        if (!missed && !declined || c.num.isBlank()) return
        if (!lookup(c.num)) recordUnanswered(c.num, c.date)
        if (missed) maybeReply(c.num, c.sub, isCall = true)
    }

    private fun maybeReply(number: String, sub: Int?, isCall: Boolean) {
        val s = autoReply
        val key = numberKey(number)
        val now = clock()
        val known = if (s.contactsOnly) lookup(number) else true
        val last = synchronized(replied) { replied[key] }
        if (!AutoReply.shouldReply(s, number, known, last, now, isCall)) return
        synchronized(replied) { replied[key] = now }
        Thread { runCatching { sendSms(number, s.text.trim(), sub) } }.start()
    }

    // MARK: suspected nuisance callers

    private fun times(key: String): List<Long> =
        p.getString("u.$key", null)?.split(",")?.mapNotNull { it.toLongOrNull() } ?: emptyList()

    @Synchronized internal fun recordUnanswered(number: String, at: Long) {
        val key = numberKey(number).takeIf { it.length >= 5 } ?: return
        val now = clock()
        val t = (times(key) + at).filter { now - it in 0..SpamCalls.WINDOW_MS }.takeLast(10)
        val was = isSpam(number)
        p.edit().putString("u.$key", t.joinToString(",")).apply()
        if (!was && isSpam(number)) onChange?.invoke()
    }

    /** Reported by the owner (true), cleared by the owner (false: never suspected again), else null. */
    fun reported(number: String): Boolean? {
        val k = "r.${numberKey(number)}"
        return if (p.contains(k)) p.getBoolean(k, false) else null
    }

    fun report(number: String, spam: Boolean) {
        val key = numberKey(number).takeIf { it.length >= 3 } ?: return
        p.edit().putBoolean("r.$key", spam).apply()
        onChange?.invoke()
    }

    fun isSpam(number: String): Boolean {
        if (number.isBlank()) return false
        reported(number)?.let { return it }
        return SpamCalls.suspected(times(numberKey(number)), clock())
    }

    /** Every reported or suspected number (keys), newest reports first, at most [cap]. */
    fun spamList(cap: Int = 300): List<String> {
        val now = clock()
        return p.all.keys.mapNotNull { k ->
            when {
                k.startsWith("r.") -> k.removePrefix("r.").takeIf { p.getBoolean(k, false) }
                k.startsWith("u.") -> k.removePrefix("u.").takeIf { reported(it) == null && SpamCalls.suspected(times(it), now) }
                else -> null
            }
        }.distinct().take(cap)
    }

    companion object { const val TAG = "Tether" }
}

/**
 * Extension `x.com.hesamnejati.duo/1`: the clients turn auto-reply on and off and report nuisance callers.
 * | type | direction | body |
 * | `x.com.hesamnejati.duo.autoreply` with id | client → phone | {on?, text?, calls?, sms?, contactsOnly?}; answered with the settings |
 * | `x.com.hesamnejati.duo.spam` with id | client → phone | {num, spam}; answered {ok} |
 * | `x.com.hesamnejati.duo.clip` with id | client → phone | {text}; put on the phone's clipboard, answered {ok} |
 * Status: {autoreply:{on, text, calls, sms, contactsOnly}, spam:[number keys]}.
 */
class DuoAssistExtension(private val app: TetherApp) : TetherExtension {
    override val id = ID
    override val types = setOf(AUTOREPLY, SPAM, CLIP)
    private var host: ExtensionHost? = null

    override fun start(host: ExtensionHost) {
        this.host = host
        app.duoAssist.onChange = { this.host?.statusChanged() }
    }
    override fun stop() { host = null; app.duoAssist.onChange = null }

    override fun onMessage(session: ExtensionSession, message: Message) {
        val b = message.b
        when (message.t) {
            AUTOREPLY -> {
                val cur = app.duoAssist.autoReply
                val next = AutoReply.Settings(
                    b.optBoolean("on", cur.on),
                    (if (b.has("text")) b.optString("text") else cur.text).trim().take(300),
                    b.optBoolean("calls", cur.calls), b.optBoolean("sms", cur.sms), b.optBoolean("contactsOnly", cur.contactsOnly))
                if (next != cur) app.duoAssist.autoReply = next
                message.id?.let { session.reply(message, settingsJson(next)) }
            }
            CLIP -> {
                val text = clipText(b)
                if (text != null) {
                    // The clipboard belongs to the main thread; writing it from the background is allowed on every Android.
                    Handler(Looper.getMainLooper()).post {
                        runCatching {
                            (app.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager)
                                .setPrimaryClip(ClipData.newPlainText("Duo", text))
                        }
                    }
                }
                message.id?.let { session.reply(message, JSONObject().put("ok", text != null)) }
            }
            SPAM -> {
                val num = b.optString("num")
                if (num.isNotBlank()) app.duoAssist.report(num, b.optBoolean("spam", true))
                message.id?.let { session.reply(message, JSONObject().put("ok", num.isNotBlank())) }
            }
        }
    }

    override fun status(): JSONObject = JSONObject().put("autoreply", settingsJson(app.duoAssist.autoReply))
        .put("spam", JSONArray(app.duoAssist.spamList()))

    companion object {
        const val ID = "x.com.hesamnejati.duo"
        const val AUTOREPLY = "$ID.autoreply"
        const val SPAM = "$ID.spam"
        const val CLIP = "$ID.clip"
        const val CLIP_MAX = 20_000

        /** The text a `clip` message carries: trimmed of nothing, cut at [CLIP_MAX]; null when it has none. */
        fun clipText(b: JSONObject): String? = b.optString("text").takeIf { it.isNotEmpty() }?.take(CLIP_MAX)

        fun settingsJson(s: AutoReply.Settings): JSONObject = JSONObject().put("on", s.on).put("text", s.text)
            .put("calls", s.calls).put("sms", s.sms).put("contactsOnly", s.contactsOnly)
    }
}

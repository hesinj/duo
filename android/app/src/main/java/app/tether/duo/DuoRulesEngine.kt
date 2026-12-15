package app.tether.duo

import android.net.Uri
import android.provider.ContactsContract.PhoneLookup
import android.util.Log
import app.tether.TetherApp
import java.util.Calendar

/** Duo: applies [CallRules] on the SIM phone (screening service and declines). */
class DuoRulesEngine(private val app: TetherApp) {
    val store = CallRulesStore(app)

    /** Test hook: the contact lookup (known, favourite) for a number. */
    internal var lookup: (String) -> Pair<Boolean, Boolean> = ::contactOf
    /** Test hook: sends a text (to, body, sub). */
    internal var sendSms: (String, String, Int?) -> Unit = { to, body, sub ->
        app.sms.send(to, body, sub, (System.currentTimeMillis() and 0x7fffffff).toInt())?.let { Log.w(TAG, "decline text not sent: $it") }
    }
    internal var clock: () -> Long = System::currentTimeMillis
    /** Test hook: whether a number is a reported or suspected nuisance caller. */
    internal var spamCheck: (String) -> Boolean = { app.duoAssist.isSpam(it) }

    /** Whether [number] is in the contacts (true too when the contacts cannot be read). */
    fun isKnown(number: String): Boolean = number.isNotBlank() && lookup(number).first

    /** True when the call from [number] on SIM [sub] must be rejected before it rings. */
    fun screen(number: String, sub: Int?): Boolean {
        val r = store.get(sub)
        if (!r.blockUnknown && !r.quiet && !r.blockSpam) return false
        val (known, fav) = if (number.isBlank()) false to false else lookup(number)
        val now = clock()
        val cal = Calendar.getInstance().apply { timeInMillis = now }
        val minute = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val spam = r.blockSpam && !known && spamCheck(number)
        val v = CallRules.decide(r, number, known, fav, minute, now, store.lastQuietReject(number), spam)
        if (v == CallRules.Verdict.REJECT_QUIET) store.quietRejected(number, now)
        if (v != CallRules.Verdict.RING) Log.i(TAG, "call rules: ${v.name.lowercase()} on sub $sub")
        return v != CallRules.Verdict.RING
    }

    /** The owner declined a ringing call from [number] on [sub]: reply with that SIM's text, if set. */
    fun declined(number: String, sub: Int?) {
        val msg = CallRules.declineReply(store.get(sub), number) ?: return
        Thread { runCatching { sendSms(number, msg, sub) } }.start()
    }

    private fun contactOf(number: String): Pair<Boolean, Boolean> = try {
        app.contentResolver.query(Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number)),
            arrayOf(PhoneLookup._ID, PhoneLookup.STARRED), null, null, null)?.use { c ->
            var fav = false
            var any = false
            while (c.moveToNext()) { any = true; if (c.getInt(1) == 1) fav = true }
            any to fav
        } ?: (false to false)
    } catch (t: Throwable) {
        // Without contacts access nobody counts as known: never block everyone because of that.
        Log.w(TAG, "contact lookup failed: ${t.javaClass.simpleName}")
        true to false
    }

    companion object { const val TAG = "Tether" }
}

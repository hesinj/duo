package app.tether.duo

import android.content.Context
import android.content.SharedPreferences
import app.tether.core.numberKey

/**
 * Duo: the owner's call rules, applied on the SIM phone so every device follows them (iPhone, second Android, this
 * phone's own screen):
 *  - block unknown callers: numbers not in the contacts (and hidden numbers) are rejected before anything rings;
 *  - quiet hours: between two times only favourite contacts ring, others are rejected quietly; the same number
 *    calling again within [REPEAT_MS] rings through (an emergency usually calls twice);
 *  - decline with a text: a call the owner declines gets an SMS reply from the SIM it came in on.
 * Each SIM has its own rules; "sub" -1 holds the defaults for SIMs without their own.
 *
 * The decision ([decide]) is pure so it is unit tested; [CallRulesStore] keeps the settings.
 */
object CallRules {
    const val REPEAT_MS = 3 * 60_000L

    data class Rules(
        val blockUnknown: Boolean = false,
        val quiet: Boolean = false,
        /** Minutes after midnight. Start after end means overnight (22:00 to 07:00). */
        val quietStart: Int = 22 * 60,
        val quietEnd: Int = 7 * 60,
        val repeatRings: Boolean = true,
        val declineText: Boolean = false,
        val declineMessage: String = "",
        /** Reject numbers reported as nuisance callers or suspected ([SpamCalls]). */
        val blockSpam: Boolean = false,
    )

    enum class Verdict { RING, REJECT_UNKNOWN, REJECT_QUIET, REJECT_SPAM }

    /** Whether [minute] (0..1439) lies in the quiet window. Equal start and end mean the whole day. */
    fun inQuiet(r: Rules, minute: Int): Boolean = when {
        r.quietStart == r.quietEnd -> true
        r.quietStart < r.quietEnd -> minute >= r.quietStart && minute < r.quietEnd
        else -> minute >= r.quietStart || minute < r.quietEnd
    }

    /**
     * @param known the number is in the contacts
     * @param favourite the contact is starred
     * @param lastRejectedAt when a call from this number was last rejected by quiet hours, or null
     */
    fun decide(r: Rules, number: String, known: Boolean, favourite: Boolean, minute: Int, now: Long,
               lastRejectedAt: Long?, spam: Boolean = false): Verdict {
        val hidden = number.isBlank()
        if (r.blockSpam && spam && !known) return Verdict.REJECT_SPAM
        if (r.blockUnknown && (hidden || !known)) return Verdict.REJECT_UNKNOWN
        if (r.quiet && inQuiet(r, minute) && !favourite) {
            val repeat = r.repeatRings && !hidden && lastRejectedAt != null && now - lastRejectedAt in 0..REPEAT_MS
            if (!repeat) return Verdict.REJECT_QUIET
        }
        return Verdict.RING
    }

    /** The SMS for a declined call, or null when that SIM does not reply (or the number cannot take a text). */
    fun declineReply(r: Rules, number: String): String? =
        r.declineMessage.trim().takeIf { r.declineText && it.isNotEmpty() && numberKey(number).length >= 5 }

    fun hhmm(minute: Int) = "%02d:%02d".format(minute / 60, minute % 60)
}

/** The rules per SIM, in their own preferences file. */
class CallRulesStore(ctx: Context) {
    private val p: SharedPreferences = ctx.getSharedPreferences("duo_call_rules", Context.MODE_PRIVATE)
    private val quietRejects = HashMap<String, Long>()

    private fun k(sub: Int, name: String) = "$sub.$name"

    /** The rules of [sub]: its own when set, else the defaults (sub -1). */
    fun get(sub: Int?): CallRules.Rules {
        val s = sub?.takeIf { p.getBoolean(k(it, "own"), false) } ?: -1
        val d = CallRules.Rules()
        return CallRules.Rules(
            p.getBoolean(k(s, "blockUnknown"), d.blockUnknown),
            p.getBoolean(k(s, "quiet"), d.quiet),
            p.getInt(k(s, "quietStart"), d.quietStart),
            p.getInt(k(s, "quietEnd"), d.quietEnd),
            p.getBoolean(k(s, "repeatRings"), d.repeatRings),
            p.getBoolean(k(s, "declineText"), d.declineText),
            p.getString(k(s, "declineMessage"), null) ?: "",
            p.getBoolean(k(s, "blockSpam"), d.blockSpam),
        )
    }

    /** Saves [r] for [sub] (-1: the defaults) and marks that SIM as having its own rules. */
    fun set(sub: Int, r: CallRules.Rules) {
        p.edit().putBoolean(k(sub, "own"), sub != -1)
            .putBoolean(k(sub, "blockUnknown"), r.blockUnknown).putBoolean(k(sub, "quiet"), r.quiet)
            .putInt(k(sub, "quietStart"), r.quietStart).putInt(k(sub, "quietEnd"), r.quietEnd)
            .putBoolean(k(sub, "repeatRings"), r.repeatRings).putBoolean(k(sub, "declineText"), r.declineText)
            .putString(k(sub, "declineMessage"), r.declineMessage)
            .putBoolean(k(sub, "blockSpam"), r.blockSpam).apply()
    }

    fun hasOwn(sub: Int) = p.getBoolean(k(sub, "own"), false)

    /** That SIM goes back to the defaults. */
    fun clearOwn(sub: Int) = p.edit().putBoolean(k(sub, "own"), false).apply()

    @Synchronized fun lastQuietReject(number: String): Long? = quietRejects[numberKey(number)]
    @Synchronized fun quietRejected(number: String, at: Long) { quietRejects[numberKey(number)] = at }
}

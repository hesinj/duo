package app.tether.ui

import android.app.AlertDialog
import android.app.TimePickerDialog
import android.text.InputType
import android.widget.EditText
import android.widget.LinearLayout
import app.tether.R
import app.tether.duo.AutoReply
import app.tether.duo.CallRules

/**
 * Duo: call rules per SIM (unknown callers, quiet hours, decline with a text). The rules run on this phone, so every
 * paired device follows them.
 */
class CallRulesActivity : Screen() {
    /** -1: the defaults for every SIM; else a subscription id. */
    private var sub = -1

    override fun build() {
        topBar(getString(R.string.duo_rules_title), true)
        hero(R.drawable.ic_ui_verified_user, getString(R.string.duo_rules_title), getString(R.string.duo_rules_row_sub))
        val store = app.duoRules.store
        val sims = app.sims.sims()

        if (sims.size > 1) {
            val pick = card()
            header(pick, getString(R.string.duo_rules_for))
            val views = mutableListOf(chip((if (sub == -1) "✓ " else "") + getString(R.string.duo_rules_all_sims)) { sub = -1; render() })
            for (s in sims) {
                val id = s.optInt("sub")
                views += chip((if (sub == id) "✓ " else "") + s.optString("name")) { sub = id; render() }
            }
            chips(pick, *views.toTypedArray())
            if (sub != -1) {
                pick.addView(muted(getString(if (store.hasOwn(sub)) R.string.duo_rules_own else R.string.duo_rules_uses_defaults))
                    .apply { setPadding(0, dp(10), 0, 0) })
            }
        }

        val r = if (sub == -1 || store.hasOwn(sub)) store.get(if (sub == -1) null else sub) else store.get(null)
        fun save(n: CallRules.Rules) { store.set(sub, n); render() }

        val block = card()
        header(block, getString(R.string.duo_rules_callers))
        row(block, R.drawable.ic_ui_verified_user, Tone.ACCENT, getString(R.string.duo_rules_block_unknown),
            getString(R.string.duo_rules_block_unknown_sub),
            end = toggle(r.blockUnknown, getString(R.string.duo_rules_block_unknown)) { save(r.copy(blockUnknown = it)) })
        val spamCount = app.duoAssist.spamList().size
        row(block, R.drawable.ic_ui_verified_user, Tone.ACCENT, getString(R.string.duo_rules_block_spam),
            getString(R.string.duo_rules_block_spam_sub, spamCount),
            end = toggle(r.blockSpam, getString(R.string.duo_rules_block_spam)) { save(r.copy(blockSpam = it)) })

        val quiet = card()
        header(quiet, getString(R.string.duo_rules_quiet))
        row(quiet, R.drawable.ic_ui_schedule, Tone.ACCENT, getString(R.string.duo_rules_quiet_switch),
            getString(R.string.duo_rules_quiet_sub),
            end = toggle(r.quiet, getString(R.string.duo_rules_quiet_switch)) { save(r.copy(quiet = it)) })
        if (r.quiet) {
            row(quiet, null, Tone.NEUTRAL, getString(R.string.duo_rules_from), end = value(CallRules.hhmm(r.quietStart))) {
                TimePickerDialog(this, { _, h, m -> save(r.copy(quietStart = h * 60 + m)) }, r.quietStart / 60, r.quietStart % 60, true).show()
            }
            row(quiet, null, Tone.NEUTRAL, getString(R.string.duo_rules_to), end = value(CallRules.hhmm(r.quietEnd))) {
                TimePickerDialog(this, { _, h, m -> save(r.copy(quietEnd = h * 60 + m)) }, r.quietEnd / 60, r.quietEnd % 60, true).show()
            }
            row(quiet, null, Tone.NEUTRAL, getString(R.string.duo_rules_repeat), getString(R.string.duo_rules_repeat_sub),
                end = toggle(r.repeatRings, getString(R.string.duo_rules_repeat)) { save(r.copy(repeatRings = it)) })
        }

        val decline = card()
        header(decline, getString(R.string.duo_rules_decline))
        row(decline, R.drawable.ic_ui_call, Tone.ACCENT, getString(R.string.duo_rules_decline_switch),
            getString(R.string.duo_rules_decline_sub),
            end = toggle(r.declineText, getString(R.string.duo_rules_decline_switch)) { on ->
                save(r.copy(declineText = on, declineMessage = r.declineMessage.ifBlank { getString(R.string.duo_rules_decline_default) }))
            })
        if (r.declineText) {
            row(decline, null, Tone.NEUTRAL, getString(R.string.duo_rules_message), r.declineMessage, end = chevron()) {
                val field = EditText(this).apply {
                    setText(r.declineMessage); inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
                    setSelection(text.length)
                }
                val wrap = LinearLayout(this).apply { setPadding(dp(20), dp(8), dp(20), 0); addView(field, LinearLayout.LayoutParams(-1, -2)) }
                AlertDialog.Builder(this).setTitle(R.string.duo_rules_message).setView(wrap)
                    .setPositiveButton(android.R.string.ok) { _, _ -> field.text.toString().trim().takeIf { it.isNotEmpty() }?.let { save(r.copy(declineMessage = it)) } }
                    .setNegativeButton(android.R.string.cancel, null).show()
            }
        }

        autoReplyCard()

        if (sub != -1 && store.hasOwn(sub)) {
            content.addView(link(getString(R.string.duo_rules_use_defaults)) { store.clearOwn(sub); render() })
        }
        content.addView(muted(getString(R.string.duo_rules_footer)).apply { setPadding(dp(4), dp(4), dp(4), dp(8)) })
    }

    /** Auto-reply is the same for every SIM: a reply goes out on the SIM the call or text came in on. */
    private fun autoReplyCard() {
        val assist = app.duoAssist
        val a = assist.autoReply
        fun save(n: AutoReply.Settings) { assist.autoReply = n; render() }
        val card = card()
        header(card, getString(R.string.duo_auto_title))
        row(card, R.drawable.ic_ui_schedule, Tone.ACCENT, getString(R.string.duo_auto_switch), getString(R.string.duo_auto_sub),
            end = toggle(a.on, getString(R.string.duo_auto_switch)) { on ->
                save(a.copy(on = on, text = a.text.ifBlank { getString(R.string.duo_auto_default) }))
            })
        if (!a.on) return
        row(card, null, Tone.NEUTRAL, getString(R.string.duo_rules_message), a.text, end = chevron()) {
            val field = EditText(this).apply {
                setText(a.text); inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
                setSelection(text.length)
            }
            val wrap = LinearLayout(this).apply { setPadding(dp(20), dp(8), dp(20), 0); addView(field, LinearLayout.LayoutParams(-1, -2)) }
            AlertDialog.Builder(this).setTitle(R.string.duo_rules_message).setView(wrap)
                .setPositiveButton(android.R.string.ok) { _, _ -> field.text.toString().trim().takeIf { it.isNotEmpty() }?.let { save(a.copy(text = it)) } }
                .setNegativeButton(android.R.string.cancel, null).show()
        }
        row(card, null, Tone.NEUTRAL, getString(R.string.duo_auto_calls),
            end = toggle(a.calls, getString(R.string.duo_auto_calls)) { save(a.copy(calls = it)) })
        row(card, null, Tone.NEUTRAL, getString(R.string.duo_auto_sms),
            end = toggle(a.sms, getString(R.string.duo_auto_sms)) { save(a.copy(sms = it)) })
        row(card, null, Tone.NEUTRAL, getString(R.string.duo_auto_contacts),
            end = toggle(a.contactsOnly, getString(R.string.duo_auto_contacts)) { save(a.copy(contactsOnly = it)) })
    }
}

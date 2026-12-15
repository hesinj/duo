package app.tether.ui

import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.text.InputType
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.Toast
import app.tether.R
import app.tether.duo.DuoBackup
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Duo: an encrypted backup of this phone's texts and call history (and Duo's settings and block list) to a file the
 * owner picks, and restoring one. Texts go back through "SMS Backup & Restore" (see [DuoBackup.smsXml]).
 */
class BackupActivity : Screen() {
    private var restored: DuoBackup.Contents? = null
    private var pendingPassword: CharArray? = null
    private var busy = false

    override fun build() {
        topBar(getString(R.string.duo_backup_title), true)
        val b = card()
        header(b, getString(R.string.duo_backup_make))
        row(b, R.drawable.ic_ui_lock, Tone.ACCENT, getString(R.string.duo_backup_now), getString(R.string.duo_backup_now_sub), end = chevron()) {
            if (!busy) askPassword(confirm = true) { pw -> pendingPassword = pw; create("Duo-backup-${stamp()}.duobackup", "application/octet-stream", REQ_SAVE) }
        }
        val r = card()
        header(r, getString(R.string.duo_backup_restore))
        row(r, R.drawable.ic_ui_download, Tone.ACCENT, getString(R.string.duo_backup_restore_file), getString(R.string.duo_backup_restore_sub), end = chevron()) {
            if (!busy) startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), REQ_OPEN)
        }
        restored?.let { c ->
            r.addView(muted(getString(R.string.duo_backup_restored, c.sms.size, c.calls.size, c.blocked.size)).apply { setPadding(0, dp(8), 0, dp(4)) })
            r.addView(chip(getString(R.string.duo_backup_save_xml)) { create("sms-${stamp()}.xml", "text/xml", REQ_XML) },
                LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(4); bottomMargin = dp(8) })
            r.addView(muted(getString(R.string.duo_backup_xml_hint)))
        }
        content.addView(muted(getString(R.string.duo_backup_footer)).apply { setPadding(dp(4), dp(4), dp(4), dp(8)) })
    }

    private fun stamp() = SimpleDateFormat("yyyy-MM-dd-HHmm", Locale.US).format(Date())

    private fun create(name: String, mime: String, req: Int) = startActivityForResult(
        Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(mime).putExtra(Intent.EXTRA_TITLE, name), req)

    private fun askPassword(confirm: Boolean, done: (CharArray) -> Unit) {
        fun field(hint: Int) = EditText(this).apply {
            setHint(hint); inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        }
        val p1 = field(R.string.duo_backup_password); val p2 = field(R.string.duo_backup_password_again)
        val wrap = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(8), dp(20), 0)
            addView(p1); if (confirm) addView(p2)
            if (confirm) addView(muted(getString(R.string.duo_backup_password_hint)).apply { setPadding(0, dp(8), 0, 0) })
        }
        AlertDialog.Builder(this).setTitle(R.string.duo_backup_password).setView(wrap)
            .setPositiveButton(android.R.string.ok) { _, _ ->
                val a = p1.text.toString()
                when {
                    a.length < 6 -> toast(R.string.duo_backup_password_short)
                    confirm && a != p2.text.toString() -> toast(R.string.duo_backup_password_mismatch)
                    else -> done(a.toCharArray())
                }
            }.setNegativeButton(android.R.string.cancel, null).show()
    }

    private fun toast(id: Int) = Toast.makeText(this, id, Toast.LENGTH_LONG).show()

    @Deprecated("Activity result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) { pendingPassword = null; return }
        when (requestCode) {
            REQ_SAVE -> pendingPassword?.let { pw -> pendingPassword = null; work { save(this, uri, pw); R.string.duo_backup_saved } }
            REQ_OPEN -> askPassword(confirm = false) { pw -> work { restore(uri, pw); R.string.duo_backup_restore_done } }
            REQ_XML -> restored?.let { c -> work {
                contentResolver.openOutputStream(uri)!!.use { it.write(DuoBackup.smsXml(c.sms, c.created).toByteArray()) }
                R.string.duo_backup_xml_saved
            } }
        }
    }

    private fun work(job: () -> Int) {
        busy = true
        Thread {
            val msg = try { job() } catch (e: DuoBackup.WrongPassword) { R.string.duo_backup_wrong_password }
                catch (e: DuoBackup.NotABackup) { R.string.duo_backup_not_backup }
                catch (t: Throwable) { android.util.Log.w("Tether", "backup: ${t.javaClass.simpleName}"); R.string.duo_backup_failed }
            main.post { busy = false; toast(msg); if (!isFinishing) render() }
        }.start()
    }

    private fun restore(uri: Uri, pw: CharArray) {
        val bytes = contentResolver.openInputStream(uri)!!.use { it.readBytes() }
        val c = DuoBackup.decrypt(bytes, pw)
        for ((file, values) in c.settings) if (file in SETTINGS) getSharedPreferences(file, Context.MODE_PRIVATE).edit().apply {
            clear()
            values.forEach { (k, v) -> when (v) { is Boolean -> putBoolean(k, v); is Int -> putInt(k, v); is Long -> putLong(k, v); is String -> putString(k, v) } }
        }.apply()
        c.blocked.forEach { runCatching { app.lists.setBlocked(it, true) } }
        restored = c
    }

    companion object {
        private const val REQ_SAVE = 41; private const val REQ_OPEN = 42; private const val REQ_XML = 43
        /** Duo's own settings files in a backup. */
        val SETTINGS = listOf("duo_call_rules", "duo_messengers", "duo_assist")

        /** Reads everything and writes the encrypted file (also used by tests). */
        fun save(ctx: Context, uri: Uri, pw: CharArray) {
            val app = ctx.applicationContext as app.tether.TetherApp
            val c = DuoBackup.Contents(app.sms.since(0, 1_000_000), app.callLog.since(0, 1_000_000), app.lists.blocked(),
                SETTINGS.associateWith { f -> ctx.getSharedPreferences(f, Context.MODE_PRIVATE).all }, System.currentTimeMillis())
            val bytes = DuoBackup.encrypt(c, pw)
            ctx.contentResolver.openOutputStream(uri)!!.use { it.write(bytes) }
        }
    }
}

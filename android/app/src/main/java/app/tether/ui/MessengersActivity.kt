package app.tether.ui

import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import app.tether.R
import app.tether.duo.Messengers

/** Duo: which messenger apps' notifications go to the paired devices, and notification access for Duo. */
class MessengersActivity : Screen() {

    override fun build() {
        topBar(getString(R.string.duo_notify_title), true)

        val access = Messengers.accessGranted(this)
        val a = card(tone = if (access) null else Tone.WARN)
        row(a, R.drawable.ic_ui_lock, if (access) Tone.OK else Tone.WARN,
            getString(if (access) R.string.duo_notify_access_on else R.string.duo_notify_access_off),
            getString(R.string.duo_notify_access_sub), end = chevron()) {
            runCatching { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }
        }

        val installed = Messengers.KNOWN.filterKeys(::isInstalled)
        val list = card()
        header(list, getString(R.string.duo_notify_apps))
        if (installed.isEmpty()) list.addView(muted(getString(R.string.duo_notify_none)).apply { setPadding(0, dp(8), 0, dp(8)) })
        for ((pkg, name) in installed) {
            row(list, null, Tone.NEUTRAL, name, end = toggle(Messengers.isOn(this, pkg), name) { on ->
                Messengers.setOn(this, pkg, on); Thread { app.hub.pushStatus() }.start()
            })
        }
        content.addView(muted(getString(R.string.duo_notify_footer)).apply { setPadding(dp(4), dp(4), dp(4), dp(8)) })
    }

    private fun isInstalled(pkg: String) = try { packageManager.getPackageInfo(pkg, 0); true }
        catch (_: PackageManager.NameNotFoundException) { false }
}

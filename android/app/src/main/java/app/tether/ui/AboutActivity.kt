package app.tether.ui

import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import app.tether.R

/**
 * Duo: who made the app, what it is based on, and the licences. The MIT licence of Tether asks that its copyright
 * notice travels with the software; this screen and LICENSE carry it.
 */
class AboutActivity : Screen() {

    override fun build() {
        topBar(getString(R.string.duo_about), true)

        // The logo, the name and the version, centred above the cards.
        content.addView(ImageView(this).apply {
            setImageResource(R.mipmap.ic_launcher); importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }, LinearLayout.LayoutParams(dp(96), dp(96)).apply { gravity = Gravity.CENTER_HORIZONTAL; topMargin = dp(8) })
        content.addView(text(getString(R.string.app_name), 22f, medium = true).apply {
            gravity = Gravity.CENTER; textAlignment = View.TEXT_ALIGNMENT_CENTER
        }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
        content.addView(muted(getString(R.string.duo_tagline), 14f).apply {
            gravity = Gravity.CENTER; textAlignment = View.TEXT_ALIGNMENT_CENTER
        }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(4); bottomMargin = dp(16) })

        val who = card()
        row(who, R.drawable.ic_ui_verified_user, Tone.ACCENT, getString(R.string.duo_developer), getString(R.string.duo_developer_name))
        row(who, R.drawable.ic_ui_download, Tone.NEUTRAL, getString(R.string.ui_version, versionName()))

        val origin = card()
        header(origin, getString(R.string.duo_based_on))
        row(origin, R.drawable.ic_ui_code, Tone.NEUTRAL, getString(R.string.duo_based_on_title), getString(R.string.duo_based_on_sub),
            end = chevron().apply { setImageResource(R.drawable.ic_ui_open_in_new) }) { openWeb(UPSTREAM) }

        val lic = card()
        header(lic, getString(R.string.duo_licences))
        lic.addView(muted(getString(R.string.duo_licences_body)).apply { setPadding(0, dp(4), 0, dp(8)) })
    }
}

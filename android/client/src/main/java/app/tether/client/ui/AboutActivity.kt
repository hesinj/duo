package app.tether.client.ui

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import app.tether.client.R

/**
 * Duo: who made the app, what it is based on, and the licences (Tether's MIT licence asks that its copyright notice
 * travels with the software). Opened from the Link tab.
 */
class AboutActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(col(R.color.background)) }
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; isBaselineAligned = false; gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(4), dp(10), dp(8), dp(4))
        }
        header.addView(iconButton(R.drawable.ic_arrow_back, getString(R.string.back)) { finish() })
        header.addView(label(getString(R.string.duo_about), size = 19f, bold = true).apply { setPadding(dp(8), 0, dp(8), 0) }.weight())
        root.addView(header)

        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(8), dp(20), dp(24)) }
        box.addView(ImageView(this).apply {
            setImageResource(R.mipmap.ic_launcher); importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }, LinearLayout.LayoutParams(dp(96), dp(96)).apply { gravity = Gravity.CENTER_HORIZONTAL })
        box.addView(label("Duo", size = 24f, bold = true).apply { gravity = Gravity.CENTER; textAlignment = View.TEXT_ALIGNMENT_CENTER },
            LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
        box.addView(label(getString(R.string.duo_tagline), R.color.muted, 14f).apply { gravity = Gravity.CENTER; textAlignment = View.TEXT_ALIGNMENT_CENTER },
            LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(16) })

        val version = runCatching { packageManager.getPackageInfo(packageName, 0).versionName }.getOrNull() ?: "?"
        box.addView(card().apply {
            addView(label(getString(R.string.duo_developer), R.color.muted, 13f))
            addView(label(getString(R.string.duo_developer_name), size = 17f, bold = true))
            addView(label(getString(R.string.duo_version, version), R.color.muted, 13f).apply { setPadding(0, dp(6), 0, 0) })
        })
        box.addView(card().apply {
            addView(label(getString(R.string.duo_based_on), R.color.muted, 13f))
            addView(label(getString(R.string.duo_based_on_title), size = 16f, bold = true))
            addView(label(getString(R.string.duo_based_on_sub), R.color.accent, 14f))
            // Tap opens the original project; the ripple sits over the outlined card.
            foreground = android.util.TypedValue().let { tv ->
                theme.resolveAttribute(android.R.attr.selectableItemBackground, tv, true); getDrawable(tv.resourceId)
            }
            setOnClickListener { runCatching { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(UPSTREAM))) } }
        })
        box.addView(card().apply {
            addView(label(getString(R.string.duo_licences), R.color.muted, 13f))
            addView(label(getString(R.string.duo_licences_body), size = 13f))
        })

        root.addView(ScrollView(this).apply { addView(box) }, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(root)
        fitSystemBars(root)
    }

    companion object {
        const val UPSTREAM = "https://github.com/amirwmr/tether"
    }
}

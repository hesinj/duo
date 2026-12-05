package app.tether.screens

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import app.tether.ui.AboutActivity
import app.tether.ui.MainActivity
import app.tether.ui.SettingsActivity
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import android.os.Looper
import java.io.File

/**
 * Duo: PNGs of the main screens in the light and dark themes, for the README and design review. Off by default; run
 * with DUO_SHOTS=1 (`DUO_SHOTS=1 ./gradlew :app:testDebugUnitTest --tests '*DuoScreenshots*'`), the files land in
 * app/build/duo-shots.
 */
@RunWith(ScreenRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class DuoScreenshotsTest {
    @Before fun setUp() {
        assumeTrue("set DUO_SHOTS=1 to render", System.getenv("DUO_SHOTS") == "1")
        Screens.fresh()
    }

    @Test @Config(qualifiers = "w400dp-h860dp-notnight-xhdpi") fun light() = shootAll("light")
    @Test @Config(qualifiers = "w400dp-h860dp-night-xhdpi") fun dark() = shootAll("dark")
    @Test @Config(qualifiers = "fa-w400dp-h860dp-night-xhdpi") fun persianDark() = shootAll("fa-dark")
    @Test @Config(qualifiers = "fa-w400dp-h860dp-notnight-xhdpi") fun persianLight() = shootAll("fa-light")

    private fun shootAll(theme: String) {
        shoot(MainActivity::class.java, "home-$theme")
        shoot(AboutActivity::class.java, "about-$theme")
        shoot(SettingsActivity::class.java, "settings-$theme")
    }

    private fun <A : Activity> shoot(cls: Class<A>, name: String) {
        val controller = Robolectric.buildActivity(cls).setup()
        shadowOf(Looper.getMainLooper()).idle()
        val root: View = controller.get().window.decorView
        val dm = controller.get().resources.displayMetrics
        val w = dm.widthPixels; val h = dm.heightPixels
        root.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
        root.layout(0, 0, w, h)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        root.draw(Canvas(bmp))
        val dir = File("build/duo-shots").apply { mkdirs() }
        File(dir, "$name.png").outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        controller.pause().stop().destroy()
    }
}

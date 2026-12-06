package app.tether.screens

import app.tether.R
import app.tether.screens.PhoneFixture.app
import app.tether.screens.Screens.has
import app.tether.ui.BackupActivity
import app.tether.ui.MessengersActivity
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** Duo: the messenger and backup screens open and show what they are for. */
@RunWith(ScreenRunner::class)
class DuoScreensTest {
    private fun s(id: Int) = app.getString(id)

    @Before fun setUp() { Screens.fresh() }

    @Test fun messengersScreenAsksForAccessAndListsApps() {
        val a = PhoneFixture.open(MessengersActivity::class.java).get()
        assertTrue(has(a, s(R.string.duo_notify_title)))
        assertTrue(has(a, s(R.string.duo_notify_access_off)))
        assertTrue(has(a, s(R.string.duo_notify_apps)))
    }

    @Test fun backupScreenOffersBackupAndRestore() {
        val a = PhoneFixture.open(BackupActivity::class.java).get()
        assertTrue(has(a, s(R.string.duo_backup_now)))
        assertTrue(has(a, s(R.string.duo_backup_restore_file)))
    }
}

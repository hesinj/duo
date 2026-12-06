package app.tether.screens

import android.widget.Switch
import app.tether.R
import app.tether.screens.PhoneFixture.app
import app.tether.screens.Screens.byDesc
import app.tether.screens.Screens.has
import app.tether.screens.Screens.tap
import app.tether.ui.CallRulesActivity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** Duo: the call rules screen saves what the switches say, and the engine follows it. */
@RunWith(ScreenRunner::class)
class DuoCallRulesScreenTest {
    private fun s(id: Int) = app.getString(id)

    @Before fun setUp() {
        Screens.fresh()
        app.getSharedPreferences("duo_call_rules", 0).edit().clear().commit()
    }

    @Test fun switchesSaveTheRulesAndShowTheirDetails() {
        val a = PhoneFixture.open(CallRulesActivity::class.java).get()
        assertFalse(has(a, s(R.string.duo_rules_from)))
        tap(byDesc(a, s(R.string.duo_rules_quiet_switch)) as Switch); Screens.idle()
        assertTrue(app.duoRules.store.get(null).quiet)
        assertTrue(has(a, s(R.string.duo_rules_from)) && has(a, "22:00") && has(a, "07:00"))

        tap(byDesc(a, s(R.string.duo_rules_decline_switch)) as Switch); Screens.idle()
        val r = app.duoRules.store.get(null)
        assertTrue(r.declineText)
        assertEquals("a default message is filled in", s(R.string.duo_rules_decline_default), r.declineMessage)
    }

    @Test fun engineRejectsUnknownAndRepliesToDeclines() {
        val e = app.duoRules
        e.lookup = { n -> (n == "+989120000001") to false }
        val sent = mutableListOf<String>()
        e.sendSms = { to, body, _ -> synchronized(sent) { sent += "$to:$body" } }
        e.store.set(-1, e.store.get(null).copy(blockUnknown = true, declineText = true, declineMessage = "Later"))
        assertTrue(e.screen("+989129999999", null))
        assertFalse(e.screen("+989120000001", null))
        e.declined("+989120000001", null)
        val until = System.currentTimeMillis() + 2000
        while (synchronized(sent) { sent.isEmpty() } && System.currentTimeMillis() < until) Thread.sleep(20)
        assertEquals(listOf("+989120000001:Later"), synchronized(sent) { sent.toList() })
    }

    @Test fun aSimCanHaveItsOwnRules() {
        val st = app.duoRules.store
        st.set(-1, st.get(null).copy(blockUnknown = true))
        assertTrue("a SIM without its own rules follows the defaults", st.get(7).blockUnknown)
        st.set(7, st.get(7).copy(blockUnknown = false))
        assertFalse(st.get(7).blockUnknown); assertTrue(st.get(8).blockUnknown)
        st.clearOwn(7)
        assertTrue(st.get(7).blockUnknown)
    }
}

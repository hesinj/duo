package app.tether.duo

import app.tether.duo.CallRules.Rules
import app.tether.duo.CallRules.Verdict
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CallRulesTest {
    private val now = 1_000_000_000L

    @Test fun noRulesRingsEveryone() {
        assertEquals(Verdict.RING, CallRules.decide(Rules(), "", false, false, 3 * 60, now, null))
        assertEquals(Verdict.RING, CallRules.decide(Rules(), "+989121234567", false, false, 3 * 60, now, null))
    }

    @Test fun blockUnknownRejectsStrangersAndHiddenNumbers() {
        val r = Rules(blockUnknown = true)
        assertEquals(Verdict.REJECT_UNKNOWN, CallRules.decide(r, "+989121234567", false, false, 600, now, null))
        assertEquals(Verdict.REJECT_UNKNOWN, CallRules.decide(r, "", false, false, 600, now, null))
        assertEquals(Verdict.RING, CallRules.decide(r, "+989121234567", true, false, 600, now, null))
    }

    @Test fun overnightQuietWindow() {
        val r = Rules(quiet = true, quietStart = 22 * 60, quietEnd = 7 * 60)
        assertTrue(CallRules.inQuiet(r, 23 * 60))
        assertTrue(CallRules.inQuiet(r, 0))
        assertTrue(CallRules.inQuiet(r, 6 * 60 + 59))
        assertFalse(CallRules.inQuiet(r, 7 * 60))
        assertFalse(CallRules.inQuiet(r, 12 * 60))
        assertTrue(CallRules.inQuiet(r, 22 * 60))
    }

    @Test fun daytimeWindowAndWholeDay() {
        val day = Rules(quiet = true, quietStart = 9 * 60, quietEnd = 17 * 60)
        assertTrue(CallRules.inQuiet(day, 12 * 60)); assertFalse(CallRules.inQuiet(day, 8 * 60)); assertFalse(CallRules.inQuiet(day, 17 * 60))
        assertTrue(CallRules.inQuiet(Rules(quiet = true, quietStart = 0, quietEnd = 0), 15 * 60))
    }

    @Test fun quietHoursLetFavouritesAndRepeatCallersThrough() {
        val r = Rules(quiet = true)
        val n = "+989121234567"
        assertEquals(Verdict.REJECT_QUIET, CallRules.decide(r, n, true, false, 23 * 60, now, null))
        assertEquals(Verdict.RING, CallRules.decide(r, n, true, true, 23 * 60, now, null))
        assertEquals(Verdict.RING, CallRules.decide(r, n, false, false, 23 * 60, now, now - 60_000))
        assertEquals("too late for a repeat", Verdict.REJECT_QUIET, CallRules.decide(r, n, false, false, 23 * 60, now, now - 4 * 60_000))
        assertEquals(Verdict.REJECT_QUIET, CallRules.decide(r.copy(repeatRings = false), n, false, false, 23 * 60, now, now - 60_000))
        assertEquals("outside the window", Verdict.RING, CallRules.decide(r, n, false, false, 12 * 60, now, null))
        assertEquals("hidden numbers never count as a repeat", Verdict.REJECT_QUIET, CallRules.decide(r, "", false, false, 23 * 60, now, now - 1000))
    }

    @Test fun declineReplyOnlyWhenOnAndTextable() {
        val r = Rules(declineText = true, declineMessage = "  Call you later  ")
        assertEquals("Call you later", CallRules.declineReply(r, "+989121234567"))
        assertNull(CallRules.declineReply(r.copy(declineText = false), "+989121234567"))
        assertNull(CallRules.declineReply(r.copy(declineMessage = " "), "+989121234567"))
        assertNull("hidden or short numbers get no text", CallRules.declineReply(r, ""))
        assertNull(CallRules.declineReply(r, "123"))
    }

    @Test fun hhmm() { assertEquals("07:05", CallRules.hhmm(7 * 60 + 5)); assertEquals("22:00", CallRules.hhmm(22 * 60)) }
}

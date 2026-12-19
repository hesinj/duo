package app.tether.duo

import android.provider.CallLog
import app.tether.core.CallEntry
import app.tether.core.Sms
import app.tether.duo.CallRules.Rules
import app.tether.duo.CallRules.Verdict
import app.tether.screens.PhoneFixture.app
import app.tether.screens.ScreenRunner
import app.tether.screens.Screens
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(ScreenRunner::class)
class DuoAssistTest {
    private val now = 2_000_000_000_000L
    private val on = AutoReply.Settings(on = true, text = "Driving")

    @Before fun setUp() {
        Screens.fresh()
        app.getSharedPreferences("duo_assist", 0).edit().clear().commit()
    }

    @Test fun autoReplyGoesOnlyToPhonesOncePerTwoHours() {
        assertTrue(AutoReply.shouldReply(on, "09121234567", true, null, now, isCall = true))
        assertTrue(AutoReply.shouldReply(on, "+98 912 123 4567", true, null, now, isCall = false))
        assertTrue(AutoReply.shouldReply(on, "۰۹۱۲۱۲۳۴۵۶۷", true, null, now, isCall = false))
        assertFalse("short codes", AutoReply.shouldReply(on, "8282", true, null, now, isCall = false))
        assertFalse("advertising senders", AutoReply.shouldReply(on, "300012345678", true, null, now, isCall = false))
        assertFalse("senders with letters", AutoReply.shouldReply(on, "MyBank", true, null, now, isCall = false))
        assertFalse("off", AutoReply.shouldReply(on.copy(on = false), "09121234567", true, null, now, isCall = true))
        assertFalse("no text", AutoReply.shouldReply(on.copy(text = " "), "09121234567", true, null, now, isCall = true))
        assertFalse("calls off", AutoReply.shouldReply(on.copy(calls = false), "09121234567", true, null, now, isCall = true))
        assertFalse("contacts only", AutoReply.shouldReply(on.copy(contactsOnly = true), "09121234567", false, null, now, isCall = true))
        assertFalse("answered an hour ago", AutoReply.shouldReply(on, "09121234567", true, now - 3_600_000, now, isCall = true))
        assertTrue("answered three hours ago", AutoReply.shouldReply(on, "09121234567", true, now - 3 * 3_600_000, now, isCall = true))
    }

    @Test fun threeUnansweredCallsInAWeekMakeASuspect() {
        val day = 86_400_000L
        assertFalse(SpamCalls.suspected(listOf(now - day, now), now))
        assertTrue(SpamCalls.suspected(listOf(now - 2 * day, now - day, now), now))
        assertFalse("older than a week", SpamCalls.suspected(listOf(now - 9 * day, now - 8 * day, now), now))
    }

    @Test fun spamOnlyRejectsUnknownNumbersWhenOn() {
        val r = Rules(blockSpam = true)
        assertEquals(Verdict.REJECT_SPAM, CallRules.decide(r, "09121234567", false, false, 600, now, null, spam = true))
        assertEquals(Verdict.RING, CallRules.decide(r, "09121234567", true, false, 600, now, null, spam = true))
        assertEquals(Verdict.RING, CallRules.decide(Rules(), "09121234567", false, false, 600, now, null, spam = true))
    }

    @Test fun assistRepliesOnceAndCountsUnknownMissedCalls() {
        val a = app.duoAssist
        val sent = mutableListOf<String>()
        a.sendSms = { to, body, sub -> synchronized(sent) { sent += "$to:$body:$sub" } }
        a.lookup = { it == "09120000001" }
        a.clock = { now }
        a.autoReply = on
        a.onCall(CallEntry(1, "09129999999", null, now, 0, CallLog.Calls.MISSED_TYPE, 2))
        a.onSms(Sms(1, 1, "09129999999", "hi", now, 1, false, 2))
        a.onCall(CallEntry(2, "09129999999", null, now, 0, CallLog.Calls.REJECTED_TYPE, 2))
        a.onCall(CallEntry(3, "09129999999", null, now, 0, CallLog.Calls.MISSED_TYPE, 2))
        a.onCall(CallEntry(4, "09120000001", null, now, 0, CallLog.Calls.MISSED_TYPE, 1))
        val until = System.currentTimeMillis() + 2000
        while (synchronized(sent) { sent.size < 2 } && System.currentTimeMillis() < until) Thread.sleep(20)
        Thread.sleep(100)
        assertEquals(listOf("09129999999:Driving:2", "09120000001:Driving:1"), synchronized(sent) { sent.toList() })
        assertTrue("3 unanswered calls from an unknown number", a.isSpam("+989129999999"))
        assertFalse("a contact is never counted", a.isSpam("09120000001"))
        assertEquals(listOf("129999999"), a.spamList())
        a.report("09129999999", false)
        assertFalse("cleared by the owner", a.isSpam("09129999999"))
        a.report("02188888888", true)
        assertTrue(a.isSpam("+982188888888"))
    }

    @Test fun clipboardMessageCarriesTextCutAtTheLimit() {
        assertEquals("hello", DuoAssistExtension.clipText(org.json.JSONObject().put("text", "hello")))
        assertNull(DuoAssistExtension.clipText(org.json.JSONObject()))
        assertNull(DuoAssistExtension.clipText(org.json.JSONObject().put("text", "")))
        assertEquals(DuoAssistExtension.CLIP_MAX, DuoAssistExtension.clipText(org.json.JSONObject().put("text", "x".repeat(30_000)))!!.length)
    }
}

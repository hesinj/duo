package app.tether.duo

import android.app.Notification
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Intent
import android.os.Process
import android.service.notification.StatusBarNotification
import org.robolectric.RuntimeEnvironment
import app.tether.core.Message
import app.tether.core.ext.ExtensionLink
import app.tether.core.ext.ExtensionRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Duo: what a messenger notification becomes on the link, and replies going back through its action. */
@RunWith(RobolectricTestRunner::class)
class NotifyExtensionTest {
    private val ctx = RuntimeEnvironment.getApplication()

    class Link : ExtensionLink {
        override val peerName = "iPhone"; override val peerKind = "iphone"; override val transport = "memory"
        val sent = ArrayList<Message>()
        override fun send(m: Message): Boolean { sent += m; return true }
    }

    private val reg = ExtensionRegistry()
    private val link = Link()
    private lateinit var ext: NotifyExtension

    @Before fun setUp() {
        Messengers.prefs(ctx).edit().clear().commit()
        ext = NotifyExtension(ctx)
        reg.register(ext); reg.start(); reg.linkUp(link)
        reg.peerCaps(link, JSONArray(listOf("${NotifyExtension.ID}/1")))
    }

    private fun sbn(pkg: String, key: Int, build: Notification.Builder.() -> Unit): StatusBarNotification {
        val n = Notification.Builder(ctx, "x").setSmallIcon(android.R.drawable.sym_def_app_icon).apply(build).build()
        return StatusBarNotification(pkg, pkg, key, null, 0, 0, 0, n, Process.myUserHandle(), 1000L)
    }

    private fun replyAction(): Notification.Action {
        val pi = PendingIntent.getBroadcast(ctx, 0, Intent("reply"), PendingIntent.FLAG_MUTABLE)
        return Notification.Action.Builder(null, "Reply", pi).addRemoteInput(RemoteInput.Builder("text").build()).build()
    }

    @Test fun onlyTurnedOnMessengersAreForwarded() {
        val s = sbn("ir.eitaa.messenger", 1) { setContentTitle("Sara"); setContentText("Salam") }
        assertNull(NotifyExtension.parse(ctx, s))
        Messengers.setOn(ctx, "ir.eitaa.messenger", true)
        val n = NotifyExtension.parse(ctx, s)!!
        assertEquals("Sara", n.title); assertEquals("Salam", n.text); assertNull(n.reply)
    }

    @Test fun groupSummariesAreSkippedAndMessagingStyleShowsTheSender() {
        Messengers.setOn(ctx, "ir.nasim", true)
        assertNull(NotifyExtension.parse(ctx, sbn("ir.nasim", 2) { setContentTitle("x"); setGroup("g"); setGroupSummary(true) }))
        val me = android.app.Person.Builder().setName("Me").build()
        val ali = android.app.Person.Builder().setName("Ali").build()
        val style = Notification.MessagingStyle(me).setConversationTitle("Family").setGroupConversation(true)
            .addMessage("first", 1, ali).addMessage("dinner at 8?", 2, ali)
        val n = NotifyExtension.parse(ctx, sbn("ir.nasim", 3) { setStyle(style) })!!
        assertEquals("Family", n.title); assertEquals("Ali: dinner at 8?", n.text)
    }

    @Test fun forwardedOnceAndRepliesFireTheMessengersAction() {
        Messengers.setOn(ctx, "org.telegram.messenger", true)
        val s = sbn("org.telegram.messenger", 4) { setContentTitle("Reza"); setContentText("Hi"); addAction(replyAction()) }
        val n = NotifyExtension.parse(ctx, s)!!
        ext.posted(n); ext.posted(NotifyExtension.parse(ctx, s)!!)
        val out = link.sent.filter { it.t == NotifyExtension.ID }
        assertEquals("a re-post with the same text does not alert again", 1, out.size)
        assertEquals("Telegram", out[0].b.getString("appName")); assertTrue(out[0].b.getBoolean("reply"))

        val fired = ArrayList<String>()
        ext.fire = { _, text -> fired += text }
        assertTrue(reg.route(link, Message(NotifyExtension.REPLY, JSONObject().put("key", n.key).put("text", " ok! "), id = 9)))
        assertEquals(listOf("ok!"), fired)
        assertTrue(link.sent.last { it.re == 9 }.b.getBoolean("ok"))

        ext.removed(n.key)
        assertEquals(NotifyExtension.GONE, link.sent.last().t)
        reg.route(link, Message(NotifyExtension.REPLY, JSONObject().put("key", n.key).put("text", "late"), id = 10))
        val late = link.sent.last { it.re == 10 }.b
        assertFalse(late.getBoolean("ok")); assertEquals("gone", late.getString("why"))
    }
}

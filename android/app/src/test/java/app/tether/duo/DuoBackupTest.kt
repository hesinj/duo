package app.tether.duo

import app.tether.core.CallEntry
import app.tether.core.Sms
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Duo: the encrypted backup round-trips, refuses wrong passwords and changed bytes, and exports restorable XML. */
class DuoBackupTest {
    private val c = DuoBackup.Contents(
        listOf(Sms(1, 7, "+989121234567", "سلام <دوست> & \"خوبی\"؟\nخط دوم", 1_700_000_000_000, 1, true, 3),
               Sms(2, 7, "+989121234567", "ok", 1_700_000_100_000, 2, false, null)),
        listOf(CallEntry(5, "+989120000000", "Ali", 1_700_000_200_000, 65, 1, 3)),
        listOf("+989999999999"),
        mapOf("duo_call_rules" to mapOf("-1.quiet" to true, "-1.quietStart" to 1320, "-1.declineMessage" to "بعداً")),
        1_700_000_300_000)

    @Test fun roundTrip() {
        val file = DuoBackup.encrypt(c, "secret1".toCharArray())
        assertFalse("nothing readable in the file", String(file, Charsets.ISO_8859_1).contains("989121234567"))
        val back = DuoBackup.decrypt(file, "secret1".toCharArray())
        assertEquals(c.sms, back.sms); assertEquals(c.calls, back.calls); assertEquals(c.blocked, back.blocked)
        assertEquals(true, back.settings["duo_call_rules"]!!["-1.quiet"])
        assertEquals(1320, back.settings["duo_call_rules"]!!["-1.quietStart"])
        assertEquals("بعداً", back.settings["duo_call_rules"]!!["-1.declineMessage"])
        assertEquals(c.created, back.created)
    }

    @Test fun wrongPasswordAndTamperingAreRefused() {
        val file = DuoBackup.encrypt(c, "secret1".toCharArray())
        try { DuoBackup.decrypt(file, "secret2".toCharArray()); fail() } catch (_: DuoBackup.WrongPassword) {}
        val changed = file.copyOf().also { it[it.size - 20] = (it[it.size - 20] + 1).toByte() }
        try { DuoBackup.decrypt(changed, "secret1".toCharArray()); fail() } catch (_: DuoBackup.WrongPassword) {}
        try { DuoBackup.decrypt("hello world, this is not it at all....................".toByteArray(), "x".toCharArray()); fail() }
        catch (_: DuoBackup.NotABackup) {}
    }

    @Test fun xmlForSmsBackupAndRestoreEscapesEverything() {
        val x = DuoBackup.smsXml(c.sms, c.created)
        assertTrue(x.contains("<smses count=\"2\""))
        assertTrue(x.contains("body=\"سلام &lt;دوست&gt; &amp; &quot;خوبی&quot;؟&#10;خط دوم\""))
        assertTrue(x.contains("type=\"2\"") && x.contains("read=\"0\"") && x.contains("sub_id=\"3\""))
        // Well-formed: a real XML parser reads it back.
        val doc = javax.xml.parsers.DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(x.byteInputStream())
        assertEquals(2, doc.getElementsByTagName("sms").length)
        assertEquals("سلام <دوست> & \"خوبی\"؟\nخط دوم", doc.getElementsByTagName("sms").item(0).attributes.getNamedItem("body").nodeValue)
    }
}

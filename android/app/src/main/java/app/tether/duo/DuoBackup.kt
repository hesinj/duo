package app.tether.duo

import app.tether.core.CallEntry
import app.tether.core.Sms
import org.json.JSONArray
import org.json.JSONObject
import java.security.SecureRandom
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * Duo: an encrypted backup of the SIM phone's texts and call history, plus Duo's own settings (call rules, messenger
 * choices) and the block list.
 *
 * File: "DUOBK1" + salt (16) + iv (12) + AES-256-GCM(gzip-free UTF-8 JSON), the key from the password with
 * PBKDF2-HMAC-SHA256, [ITERATIONS] rounds. Without the password the file is unreadable; a wrong password or a changed
 * byte fails the GCM tag.
 */
object DuoBackup {
    private val MAGIC = "DUOBK1".toByteArray()
    const val ITERATIONS = 120_000
    const val VERSION = 1

    class Contents(val sms: List<Sms>, val calls: List<CallEntry>, val blocked: List<String>,
                   val settings: Map<String, Map<String, Any?>>, val created: Long)

    class WrongPassword : Exception("wrong password or damaged file")
    class NotABackup : Exception("not a Duo backup")

    fun toJson(c: Contents): JSONObject = JSONObject().put("v", VERSION).put("created", c.created)
        .put("sms", JSONArray().apply { c.sms.forEach { put(it.json()) } })
        .put("calls", JSONArray().apply { c.calls.forEach { put(it.json()) } })
        .put("blocked", JSONArray(c.blocked))
        .put("settings", JSONObject().apply { c.settings.forEach { (file, m) -> put(file, JSONObject().apply { m.forEach { (k, v) -> put(k, v) } }) } })

    fun fromJson(o: JSONObject): Contents {
        fun arr(n: String) = o.optJSONArray(n) ?: JSONArray()
        val sms = arr("sms").let { a -> (0 until a.length()).map { i -> a.getJSONObject(i).let { s ->
            Sms(s.optLong("id"), s.optLong("thread"), s.optString("addr"), s.optString("body"), s.optLong("date"), s.optInt("box", 1),
                s.optBoolean("read", true), if (s.has("sub")) s.optInt("sub") else null) } } }
        val calls = arr("calls").let { a -> (0 until a.length()).map { i -> a.getJSONObject(i).let { c ->
            CallEntry(c.optLong("id"), c.optString("num"), c.optString("name").takeIf { it.isNotEmpty() }, c.optLong("date"),
                c.optInt("dur"), c.optInt("type"), if (c.has("sub")) c.optInt("sub") else null) } } }
        val blocked = arr("blocked").let { a -> (0 until a.length()).map { a.getString(it) } }
        val st = o.optJSONObject("settings") ?: JSONObject()
        val settings = st.keys().asSequence().associateWith { f -> st.getJSONObject(f).let { m -> m.keys().asSequence().associateWith { m.get(it) } } }
        return Contents(sms, calls, blocked, settings, o.optLong("created"))
    }

    private fun key(password: CharArray, salt: ByteArray) = SecretKeySpec(
        SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(PBEKeySpec(password, salt, ITERATIONS, 256)).encoded, "AES")

    fun encrypt(c: Contents, password: CharArray, random: SecureRandom = SecureRandom()): ByteArray {
        val salt = ByteArray(16).also(random::nextBytes); val iv = ByteArray(12).also(random::nextBytes)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key(password, salt), GCMParameterSpec(128, iv)) }
        cipher.updateAAD(MAGIC)
        return MAGIC + salt + iv + cipher.doFinal(toJson(c).toString().toByteArray(Charsets.UTF_8))
    }

    fun decrypt(file: ByteArray, password: CharArray): Contents {
        if (file.size < MAGIC.size + 28 + 16 || !file.copyOfRange(0, MAGIC.size).contentEquals(MAGIC)) throw NotABackup()
        val salt = file.copyOfRange(6, 22); val iv = file.copyOfRange(22, 34)
        val plain = try {
            Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, key(password, salt), GCMParameterSpec(128, iv)); updateAAD(MAGIC) }
                .doFinal(file, 34, file.size - 34)
        } catch (e: javax.crypto.AEADBadTagException) { throw WrongPassword() }
        return fromJson(JSONObject(String(plain, Charsets.UTF_8)))
    }

    /**
     * The texts in the XML format of "SMS Backup & Restore" (SyncTech), which can put them back into the phone's
     * messages: only the default SMS app may write them, and Duo is the phone app, not the SMS app.
     */
    fun smsXml(sms: List<Sms>, created: Long): String {
        val fmt = SimpleDateFormat("d MMM yyyy HH:mm:ss", Locale.US)
        fun esc(s: String) = buildString {
            for (ch in s) when (ch) {
                '&' -> append("&amp;"); '<' -> append("&lt;"); '>' -> append("&gt;"); '"' -> append("&quot;")
                '\n' -> append("&#10;"); '\r' -> append("&#13;")
                else -> if (ch < ' ' && ch != '\t') append("&#${ch.code};") else append(ch)
            }
        }
        val sb = StringBuilder("<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>\n")
        sb.append("<smses count=\"${sms.size}\" backup_date=\"$created\" type=\"full\">\n")
        for (m in sms.sortedBy { it.date }) {
            sb.append("  <sms protocol=\"0\" address=\"${esc(m.addr)}\" date=\"${m.date}\" type=\"${m.box}\" subject=\"null\" ")
                .append("body=\"${esc(m.body)}\" toa=\"null\" sc_toa=\"null\" service_center=\"null\" read=\"${if (m.read) 1 else 0}\" ")
                .append("status=\"-1\" locked=\"0\" date_sent=\"0\" sub_id=\"${m.sub ?: -1}\" readable_date=\"${esc(fmt.format(Date(m.date)))}\" ")
                .append("contact_name=\"(Unknown)\" />\n")
        }
        return sb.append("</smses>\n").toString()
    }
}

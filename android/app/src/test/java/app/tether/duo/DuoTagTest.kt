package app.tether.duo

import app.tether.link.BlePeripheral
import org.junit.Assert.assertEquals
import org.junit.Test

/** Duo: the advertised key tag matches what the iPhone computes (ios DuoTagTests uses the same fixture). */
class DuoTagTest {
    @Test fun firstFourBytesOfSha256() {
        val key = byteArrayOf(4) + ByteArray(64) { (it + 1).toByte() }
        assertEquals("0ed3a6ab", BlePeripheral.duoTag(key).joinToString("") { "%02x".format(it) })
    }
}

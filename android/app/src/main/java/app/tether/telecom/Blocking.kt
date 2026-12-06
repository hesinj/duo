package app.tether.telecom

import android.telecom.Call
import android.telecom.CallScreeningService
import android.util.Log
import app.tether.TetherApp

/**
 * Rejects calls from blocked numbers before they ring anywhere (Android phone, iPhone, Mac). Telecom binds the default
 * phone app's screening service for every incoming call; numbers in Android's own block list are normally
 * stopped even earlier by the system, this also covers Tether's own list.
 */
class TetherScreeningService : CallScreeningService() {
    override fun onScreenCall(details: Call.Details) {
        val num = details.handle?.schemeSpecificPart ?: ""
        // Before Android 10 only incoming calls are screened (and the direction field does not exist).
        val incoming = android.os.Build.VERSION.SDK_INT < 29 || details.callDirection == Call.Details.DIRECTION_INCOMING
        val app = application as TetherApp
        val listed = incoming && runCatching { app.lists.isBlocked(num) }.getOrDefault(false)
        if (listed) Log.i(CallRegistry.TAG, "screening: blocked caller rejected")
        // Duo: unknown callers and quiet hours (per SIM).
        val ruled = incoming && !listed && runCatching { app.duoRules.screen(num, app.sims.subFor(details.accountHandle)) }
            .onFailure { Log.w(CallRegistry.TAG, "call rules failed: ${it.javaClass.simpleName}") }.getOrDefault(false)
        val blocked = listed || ruled
        respondToCall(details, CallResponse.Builder()
            .setDisallowCall(blocked).setRejectCall(blocked).setSkipNotification(blocked)
            .setSkipCallLog(false).build())
    }
}

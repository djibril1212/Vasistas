package dev.vasistas.phone;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Receives the key of a new session from adb. The manifest keeps every other app out. */
public final class SessionReceiver extends BroadcastReceiver {
    @Override public void onReceive(Context context, Intent intent) {
        String token = intent.getStringExtra("token");
        if (token == null || token.length() < 32) {
            setResultData("VASISTAS_NO_TOKEN");
        } else if (!PhoneService.running()) {
            setResultData("VASISTAS_SERVICE_OFF");
        } else {
            Session.begin(token);
            setResultData("VASISTAS_READY");
        }
    }
}

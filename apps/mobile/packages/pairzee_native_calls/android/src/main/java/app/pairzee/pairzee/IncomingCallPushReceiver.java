package app.pairzee.pairzee;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.util.Log;
import java.util.HashMap;
import java.util.Map;

/**
 * Receive only the call transport directly from the protected FCM broadcast.
 * The FlutterFire receiver stays registered for other push, token, and tap behavior.
 */
public final class IncomingCallPushReceiver extends BroadcastReceiver {
    private static final String RECEIVE = "com.google.android.c2dm.intent.RECEIVE";
    private static final String[] FIELDS = {
        "type", "callId", "pairId", "recipientId", "expiresAt", "mode", "ringOrder"
    };

    @Override public void onReceive(Context context, Intent intent) {
        if (intent == null || !RECEIVE.equals(intent.getAction())) return;
        Bundle extras = intent.getExtras();
        if (extras == null) return;
        Map<String, String> data = new HashMap<>();
        for (String key : FIELDS) {
            String value = extras.getString(key);
            if (value != null) data.put(key, value);
        }
        if (!IncomingCallSignal.isDirectType(data.get("type"))) return;
        boolean handled = PairzeeNativeCallsPlugin.handleDirectPush(context, data);
        if ((context.getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            // No token, identity, call ID, notification content or recipient data in the log.
            Log.d("PairzeeCall", handled ? "direct push handled" : "direct push skipped");
        }
    }
}

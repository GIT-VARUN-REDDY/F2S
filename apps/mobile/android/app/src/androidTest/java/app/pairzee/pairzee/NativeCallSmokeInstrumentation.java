package app.pairzee.pairzee;

import android.app.Activity;
import android.app.Instrumentation;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.os.SystemClock;
import android.service.notification.StatusBarNotification;
import java.util.UUID;

public final class NativeCallSmokeInstrumentation extends Instrumentation {
    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        start();
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        Context app = getTargetContext();
        SharedPreferences fixture = app.getSharedPreferences("pairzee_native_rings", Context.MODE_PRIVATE);
        String ring = UUID.randomUUID().toString();
        long expires = System.currentTimeMillis() + 40_000;
        try {
            require(fixture.edit().putString("account", "fixture-account")
                .putString("pair", "fixture-pair").commit(), "test scope");
            NotificationManager manager = app.getSystemService(NotificationManager.class);
            require(manager != null && manager.areNotificationsEnabled(), "notification permission");
            deliver(app, "native_call_ring_v2", ring, "wrong-account", expires);
            require(find(manager, ring) == null, "wrong-account ring rejected");
            deliver(app, "native_call_ring_v2", ring, "fixture-account", expires);
            StatusBarNotification shown = waitFor(manager, ring, true);
            require(shown != null, "native call card posted");
            require(Notification.CATEGORY_CALL.equals(shown.getNotification().category), "call category");
            require((shown.getNotification().flags & Notification.FLAG_ONGOING_EVENT) != 0, "ongoing ring");
            deliver(app, "native_call_dismiss_v2", ring, "fixture-account", expires);
            waitFor(manager, ring, false);
            deliver(app, "native_call_ring_v2", ring, "fixture-account", expires);
            SystemClock.sleep(250);
            require(find(manager, ring) == null, "late duplicate cannot revive ended ring");
            result.putString("stream", "\nPAIRZEE_NATIVE_CALL_SMOKE_PASS\n");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("stream", "\nPAIRZEE_NATIVE_CALL_SMOKE_FAIL " + e + "\n");
            finish(Activity.RESULT_CANCELED, result);
        } finally {
            NotificationManager manager = app.getSystemService(NotificationManager.class);
            if (manager != null) manager.cancel("pairzee-ring:" + ring, 401);
            fixture.edit().clear().commit();
        }
    }

    private void deliver(Context app, String type, String id, String account, long expiry) {
        Intent signal = new Intent("com.google.android.c2dm.intent.RECEIVE")
            .putExtra("type", type).putExtra("recipientId", account)
            .putExtra("pairId", "fixture-pair").putExtra("callId", id)
            .putExtra("expiresAt", Long.toString(expiry)).putExtra("mode", "audio");
        // Invoke inside the trusted test process; never expose a public debug entry point.
        runOnMainSync(() -> new IncomingCallPushReceiver().onReceive(app, signal));
    }

    private static StatusBarNotification waitFor(NotificationManager manager, String id, boolean present) {
        for (int i = 0; i < 40; i++) {
            StatusBarNotification n = find(manager, id);
            if ((n != null) == present) return n;
            SystemClock.sleep(50);
        }
        throw new AssertionError(present ? "card not posted" : "card not dismissed");
    }

    private static StatusBarNotification find(NotificationManager manager, String id) {
        for (StatusBarNotification n : manager.getActiveNotifications()) {
            if (("pairzee-ring:" + id).equals(n.getTag())) return n;
        }
        return null;
    }

    private static void require(boolean pass, String name) {
        if (!pass) throw new AssertionError(name);
    }
}

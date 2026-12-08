package app.pairzee.pairzee;

import android.app.Activity;
import android.app.Instrumentation;
import android.app.Notification;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.PictureInPictureParams;
import android.app.RemoteAction;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.service.notification.StatusBarNotification;
import android.util.Rational;
import java.util.UUID;

public final class NativeCallSmokeInstrumentation extends Instrumentation {
    private String fullScreenMode;
    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        fullScreenMode = args == null ? null : args.getString("fullScreenMode");
        start();
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        Context app = getTargetContext();
        SharedPreferences fixture = app.getSharedPreferences("pairzee_native_rings", Context.MODE_PRIVATE);
        String ring = UUID.randomUUID().toString();
        String redial = UUID.randomUUID().toString();
        String skipped = UUID.randomUUID().toString();
        UUID noFullScreen = UUID.randomUUID();
        long order = System.currentTimeMillis();
        long expires = order + 40_000;
        try {
            require(fixture.edit().putString("account", "fixture-account")
                .putString("pair", "fixture-pair").commit(), "test scope");
            NotificationManager manager = app.getSystemService(NotificationManager.class);
            require(manager != null && manager.areNotificationsEnabled(), "notification permission");
            if (android.os.Build.VERSION.SDK_INT >= 34 && fullScreenMode != null) {
                require(manager.canUseFullScreenIntent() == "allow".equals(fullScreenMode),
                    "Android applies the test full-screen access setting");
            }
            deliver(app, "native_call_ring_v2", ring, "wrong-account", expires, order);
            require(find(manager, ring) == null, "wrong-account ring rejected");
            deliver(app, "native_call_ring_v2", ring, "fixture-account", expires, order);
            StatusBarNotification shown = waitFor(manager, ring, true);
            require(shown != null, "native call card posted");
            require(Notification.CATEGORY_CALL.equals(shown.getNotification().category), "call category");
            require((shown.getNotification().flags & Notification.FLAG_ONGOING_EVENT) != 0, "ongoing ring");
            require(shown.getNotification().actions != null && shown.getNotification().actions.length >= 2,
                "ring exposes answer and decline");
            require(shown.getNotification().getTimeoutAfter() > 30_000, "ring uses the call deadline");
            SystemClock.sleep(3_500);
            require(find(manager, ring) != null, "ring notification remains past banner timeout");
            deliver(app, "native_call_ring_v2", redial, "fixture-account", expires, order + 1);
            waitFor(manager, redial, true);
            waitFor(manager, ring, false);
            deliver(app, "native_call_dismiss_v2", ring, "fixture-account", expires, order);
            require(find(manager, redial) != null, "late dismissal of A does not clear redial B");
            deliver(app, "native_call_ring_v2", ring, "fixture-account", expires, order);
            require(find(manager, ring) == null, "late duplicate of A cannot replace B");
            deliver(app, "native_call_dismiss_v2", skipped, "fixture-account", expires, order + 2);
            waitFor(manager, redial, false);
            deliver(app, "native_call_ring_v2", skipped, "fixture-account", expires, order + 2);
            deliver(app, "native_call_ring_v2", redial, "fixture-account", expires, order + 1);
            SystemClock.sleep(250);
            require(find(manager, skipped) == null, "dismiss-before-ring suppresses canceled call C");
            require(find(manager, redial) == null, "older B cannot revive after C");
            // Capture the path used in-app and when Android doesn't allow a lock-screen activity.
            int icon = app.getResources().getIdentifier("ic_pairzee_notification", "drawable", app.getPackageName());
            Intent launch = app.getPackageManager().getLaunchIntentForPackage(app.getPackageName());
            require(launch != null && icon != 0, "fallback fixture");
            PendingIntent action = PendingIntent.getActivity(app, 0, launch, PendingIntent.FLAG_IMMUTABLE);
            if (Build.VERSION.SDK_INT >= 35) {
                // Exercise the same parameters the real Activity uses without
                // giving the instrumentation a way to create a live call.
                PictureInPictureParams inactive = CallPipParams.build(null);
                require(!inactive.isAutoEnterEnabled(), "no PiP without an active call");
                require(inactive.getActions().isEmpty(), "no stale PiP actions");
                RemoteAction hangup = new RemoteAction(Icon.createWithResource(app, icon), "End call",
                    "End Pairzee call", action);
                PictureInPictureParams active = CallPipParams.build(hangup);
                require(active.isAutoEnterEnabled(), "active call follows Home into PiP");
                require(new Rational(3, 4).equals(active.getAspectRatio()), "portrait call PiP");
                require(active.getActions().size() == 1, "PiP has a single End call action");
            }
            Class<?> surface = app.getClassLoader().loadClass("app.pairzee.pairzee.IncomingCallSurface");
            java.lang.reflect.Method show = surface.getDeclaredMethod("show", Context.class, UUID.class, long.class, boolean.class,
                int.class, PendingIntent.class, PendingIntent.class, PendingIntent.class, PendingIntent.class);
            show.setAccessible(true);
            require(Boolean.TRUE.equals(show.invoke(null, app, noFullScreen, System.currentTimeMillis() + 8_000,
                false, icon, action, action, action, null)), "fallback rings without full-screen intent");
            Notification fallback = waitFor(manager, noFullScreen.toString(), true).getNotification();
            require(fallback.fullScreenIntent == null && fallback.actions != null && fallback.actions.length == 2,
                "fallback has both actions without launching a lock-screen activity");
            require((fallback.flags & Notification.FLAG_INSISTENT) != 0, "fallback keeps ringing policy");
            result.putString("stream", "\nPAIRZEE_NATIVE_CALL_SMOKE_PASS\n");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("stream", "\nPAIRZEE_NATIVE_CALL_SMOKE_FAIL " + e + "\n");
            finish(Activity.RESULT_CANCELED, result);
        } finally {
            NotificationManager manager = app.getSystemService(NotificationManager.class);
            if (manager != null) {
                manager.cancel("pairzee-ring:" + ring, 401);
                manager.cancel("pairzee-ring:" + redial, 401);
                manager.cancel("pairzee-ring:" + skipped, 401);
                manager.cancel("pairzee-ring:" + noFullScreen, 401);
            }
            fixture.edit().clear().commit();
        }
    }

    private void deliver(Context app, String type, String id, String account, long expiry, long order) {
        Intent signal = new Intent("com.google.android.c2dm.intent.RECEIVE")
            .putExtra("type", type).putExtra("recipientId", account)
            .putExtra("pairId", "fixture-pair").putExtra("callId", id)
            .putExtra("expiresAt", Long.toString(expiry)).putExtra("ringOrder", Long.toString(order))
            .putExtra("mode", "audio");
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

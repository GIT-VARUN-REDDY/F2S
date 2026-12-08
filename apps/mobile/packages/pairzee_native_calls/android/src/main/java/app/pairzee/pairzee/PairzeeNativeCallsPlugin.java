package app.pairzee.pairzee;

import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;

import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry;

/** Uses Flutter's plugin registrant in the Firebase background isolate. */
public final class PairzeeNativeCallsPlugin implements FlutterPlugin, ActivityAware,
        MethodChannel.MethodCallHandler, PluginRegistry.NewIntentListener {
    private static final String CHANNEL = "app.pairzee/native_calls";
    static final String ACTION = "app.pairzee.pairzee.NATIVE_CALL_ACTION";
    static final String LIVE = "live";
    static final String NONCE = "nonce";
    static final String EXPIRES = "expires";
    private static final String ACCOUNT = "account";
    private static final String PAIR = "pair";
    private static final String ACTION_ID = "action_id";
    private static final String ACTION_VERB = "action_verb";
    private static final String ACTION_EXPIRY = "action_expiry";
    private static final long TOMBSTONE_MS = 65_000;
    private static final String RING_ORDER = "ring_order";
    private static final String ORDER_UNTIL = "ring_order_until";
    private final OutgoingRingbackTone ringback = new OutgoingRingbackTone();
    private final ReconnectingTone reconnecting = new ReconnectingTone();
    private Context context;
    private MethodChannel channel;
    private ActivityPluginBinding binding;

    @Override public void onAttachedToEngine(FlutterPluginBinding b) {
        context = b.getApplicationContext();
        channel = new MethodChannel(b.getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this);
    }

    @Override public void onDetachedFromEngine(FlutterPluginBinding b) {
        ringback.stop();
        reconnecting.stop();
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
    }

    @Override public void onAttachedToActivity(ActivityPluginBinding b) {
        binding = b;
        b.addOnNewIntentListener(this);
        onNewIntent(b.getActivity().getIntent());
    }

    @Override public void onReattachedToActivityForConfigChanges(ActivityPluginBinding b) {
        onAttachedToActivity(b);
    }

    @Override public void onDetachedFromActivityForConfigChanges() { onDetachedFromActivity(); }
    @Override public void onDetachedFromActivity() {
        if (binding != null) binding.removeOnNewIntentListener(this);
        binding = null;
    }

    @Override public boolean onNewIntent(Intent intent) {
        if (intent == null || intent.getAction() == null || !intent.getAction().startsWith(ACTION + ".")) return false;
        SharedPreferences prefs = prefs();
        String id = intent.getStringExtra("callId");
        String nonce = intent.getStringExtra("nonce");
        String verb = intent.getStringExtra("verb");
        long now = System.currentTimeMillis();
        long expires = prefs.getLong(EXPIRES, 0);
        if (id == null || nonce == null || !id.equals(prefs.getString(LIVE, null))
                || !nonce.equals(prefs.getString(NONCE, null)) || expires <= now) return true;
        if (!"answer".equals(verb) && !"decline".equals(verb) && !"open".equals(verb)) return true;
        if ("open".equals(verb)) {
            // Open the existing in-app call screen. It must still receive authenticated
            // signaling and show its own answer/decline controls.
            return true;
        }
        boolean saved = prefs.edit().putString(ACTION_ID, id).putString(ACTION_VERB, verb)
            .putLong(ACTION_EXPIRY, expires).commit();
        if (!saved) return true;
        closeRing(id, now);
        if (channel != null) channel.invokeMethod("actionReady", null);
        return true;
    }

    @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "scope":
                if (binding == null) { result.success(false); return; }
                result.success(scope(call.argument("accountId"), call.argument("pairId")));
                break;
            case "fullScreenAccess":
                NotificationManager nm = context.getSystemService(NotificationManager.class);
                result.success(Build.VERSION.SDK_INT >= 34 && nm != null ? nm.canUseFullScreenIntent() : null);
                break;
            case "openFullScreenSettings":
                if (Build.VERSION.SDK_INT < 34 || binding == null) { result.success(false); return; }
                try {
                    binding.getActivity().startActivity(new Intent(
                        Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                        Uri.fromParts("package", context.getPackageName(), null)));
                    result.success(true);
                } catch (android.content.ActivityNotFoundException | SecurityException blocked) {
                    result.success(false);
                }
                break;
            case "ringback":
                if (Boolean.TRUE.equals(call.arguments)) {
                    if (binding != null) ringback.start();
                } else {
                    ringback.stop();
                }
                result.success(null);
                break;
            case "reconnectingTone":
                if (Boolean.TRUE.equals(call.arguments)) {
                    reconnecting.start();
                } else {
                    reconnecting.stop();
                }
                result.success(null);
                break;
            case "push":
                result.success(push(call.arguments, true));
                break;
            case "foreground":
                result.success(binding != null && push(call.arguments, false));
                break;
            case "dismiss":
                if (binding == null) { result.success(false); return; }
                String id = call.argument("callId");
                if (id != null && id.equals(prefs().getString(LIVE, null))) {
                    closeRing(id, System.currentTimeMillis());
                }
                result.success(true);
                break;
            case "consume":
                if (binding == null) { result.success(null); return; }
                result.success(consume());
                break;
            default: result.notImplemented();
        }
    }

    private SharedPreferences prefs() {
        return ringPrefs(context);
    }

    static SharedPreferences ringPrefs(Context context) {
        return context.getSharedPreferences("pairzee_native_rings", Context.MODE_PRIVATE);
    }

    private boolean scope(String account, String pair) {
        SharedPreferences p = prefs();
        String current = p.getString(LIVE, null);
        boolean next = account != null && !account.isEmpty() && pair != null && !pair.isEmpty();
        if (!next || !account.equals(p.getString(ACCOUNT, null)) || !pair.equals(p.getString(PAIR, null))) {
            if (current != null) closeRing(current, System.currentTimeMillis());
            SharedPreferences.Editor edit = p.edit().remove(ACTION_ID).remove(ACTION_VERB).remove(ACTION_EXPIRY).remove(RING_ORDER).remove(ORDER_UNTIL);
            if (next) edit.putString(ACCOUNT, account).putString(PAIR, pair);
            else edit.remove(ACCOUNT).remove(PAIR);
            if (!edit.commit()) return false;
        }
        // Older devices keep the existing notification until their lifecycle fallback is tested.
        if (!next || Build.VERSION.SDK_INT < 26) return false;
        IncomingCallSurface.prepareChannel(context);
        NotificationManager nm = context.getSystemService(NotificationManager.class);
        return nm != null && nm.areNotificationsEnabled()
            && nm.getNotificationChannel(IncomingCallSurface.CHANNEL) != null
            && nm.getNotificationChannel(IncomingCallSurface.CHANNEL).getImportance() > NotificationManager.IMPORTANCE_NONE;
    }

    static boolean handleDirectPush(Context context, Map<String, String> data) {
        // Android invokes the receiver on the main thread, like Flutter's channel.
        // No Flutter Engine or isolate is needed to show the card.
        PairzeeNativeCallsPlugin presenter = new PairzeeNativeCallsPlugin();
        presenter.context = context.getApplicationContext();
        return presenter.push(data, true);
    }

    private boolean push(Object raw, boolean allowFullScreen) {
        if (Build.VERSION.SDK_INT < 26 || !(raw instanceof Map)) return false;
        Map<String, String> data = new HashMap<>();
        ((Map<?, ?>) raw).forEach((k, v) -> {
            if (k instanceof String && v instanceof String) data.put((String) k, (String) v);
        });
        SharedPreferences p = prefs();
        long now = System.currentTimeMillis();
        IncomingCallSignal signal = IncomingCallSignal.decode(
            data, p.getString(ACCOUNT, null), p.getString(PAIR, null), now).orElse(null);
        if (signal == null) return false;
        String id = signal.id.toString();
        prune(p, now);
        long latest = p.getLong(ORDER_UNTIL, 0L) > now ? p.getLong(RING_ORDER, 0L) : 0L;
        String prev = p.getString(LIVE, null);
        if (signal.dismiss) {
            if (signal.ringOrder > latest) {
                // Even if a newer call's dismiss beats its ring, the backend
                // has already ended the previous call in this pair.
                if (prev != null && !id.equals(prev)) {
                    closeRing(prev, now);
                    discardAction(prev);
                }
                p.edit().putLong(RING_ORDER, signal.ringOrder)
                    .putLong(ORDER_UNTIL, now + TOMBSTONE_MS).commit();
            }
            closeRing(id, now);
            discardAction(id);
            return true;
        }
        // The socket and Firebase can present the same call. Keep the existing
        // OS card and do not replay its ringtone or vibration.
        if (id.equals(prev) && p.getLong(EXPIRES, 0L) > now) return true;
        if (signal.ringOrder <= latest || p.getLong("stop:" + id, 0) > now) return false;
        if (prev != null) {
            closeRing(prev, now);
            discardAction(prev);
        }
        String nonce = UUID.randomUUID().toString();
        PendingIntent open = action(id, nonce, "open");
        PendingIntent answer = action(id, nonce, "answer");
        PendingIntent decline = action(id, nonce, "decline");
        int icon = context.getResources().getIdentifier("ic_pairzee_notification", "drawable", context.getPackageName());
        if (open == null || answer == null || decline == null || icon == 0) return false;
        if (!p.edit().putString(LIVE, id).putString(NONCE, nonce).putLong(EXPIRES, signal.expiresAt)
            .putLong(RING_ORDER, signal.ringOrder).putLong(ORDER_UNTIL, now + TOMBSTONE_MS).commit()) return false;
        Intent fullScreen = new Intent(context, IncomingCallActivity.class)
            .setData(Uri.parse("pairzee-internal://ring/" + id + "/lock"))
            .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("callId", id).putExtra("nonce", nonce).putExtra("video", signal.video);
        PendingIntent lock = allowFullScreen ? PendingIntent.getActivity(context, 0, fullScreen,
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE) : null;
        if (IncomingCallSurface.show(context, signal.id, signal.expiresAt, signal.video,
            icon, open, answer, decline, lock)) return true;
        closeRing(id, now);
        return false;
    }

    private Map<String, Object> consume() {
        SharedPreferences p = prefs();
        String id = p.getString(ACTION_ID, null);
        if (id == null) return null;
        long deadline = p.getLong(ACTION_EXPIRY, 0);
        Map<String, Object> action = new HashMap<>();
        action.put("callId", id);
        action.put("verb", p.getString(ACTION_VERB, ""));
        action.put("expiresAt", deadline);
        action.put("accountId", p.getString(ACCOUNT, ""));
        action.put("pairId", p.getString(PAIR, ""));
        if (!p.edit().remove(ACTION_ID).remove(ACTION_VERB).remove(ACTION_EXPIRY).commit()) return null;
        return deadline > System.currentTimeMillis() ? action : null;
    }

    private PendingIntent action(String id, String nonce, String verb) {
        Intent launch = launchAction(context, id, nonce, verb);
        if (launch == null) return null;
        return PendingIntent.getActivity(context, 0, launch,
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    static Intent launchAction(Context context, String id, String nonce, String verb) {
        Intent launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
        if (launch == null || launch.getComponent() == null) return null;
        // Unique immutable PendingIntents without a URI: Flutter would otherwise
        // treat this internal action as an app deep link on cold start.
        launch.setAction(ACTION + "." + id + "." + verb);
        launch.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        launch.putExtra("callId", id).putExtra("nonce", nonce).putExtra("verb", verb);
        return launch;
    }

    private void discardAction(String id) {
        SharedPreferences p = prefs();
        if (id.equals(p.getString(ACTION_ID, null))) {
            p.edit().remove(ACTION_ID).remove(ACTION_VERB).remove(ACTION_EXPIRY).commit();
        }
    }

    private void closeRing(String id, long now) {
        SharedPreferences p = prefs();
        SharedPreferences.Editor e = p.edit().putLong("stop:" + id, now + TOMBSTONE_MS);
        if (id.equals(p.getString(LIVE, null))) e.remove(LIVE).remove(NONCE).remove(EXPIRES);
        e.commit();
        try { IncomingCallSurface.dismiss(context, UUID.fromString(id)); }
        catch (IllegalArgumentException ignored) { /* Invalid local state. */ }
    }

    private void prune(SharedPreferences p, long now) {
        SharedPreferences.Editor e = p.edit();
        p.getAll().forEach((k, v) -> {
            if (k.startsWith("stop:") && (!(v instanceof Long) || (Long) v <= now)) e.remove(k);
        });
        e.apply();
    }
}

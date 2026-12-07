package app.pairzee.pairzee;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Person;
import android.content.Context;
import android.content.pm.PackageManager;
import android.media.AudioAttributes;
import android.media.RingtoneManager;
import android.os.Build;

import java.util.UUID;

/** Android-owned call presentation, separate from ordinary Firebase notifications.
 * The caller owns the live-call state and must cancel on every terminal transition.
 */
final class IncomingCallSurface {
    static final String CHANNEL = "pairzee_incoming_calls_v1";
    private static final int RING_ID = 401;
    private static final long MAX_RING_MS = 45_000L;

    private IncomingCallSurface() {}

    static long remainingRingMs(long expiresAt, long now) {
        if (expiresAt <= now) return 0L;
        return Math.min(MAX_RING_MS, expiresAt - now);
    }

    static void prepareChannel(Context context) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager == null || manager.getNotificationChannel(CHANNEL) != null) return;
        NotificationChannel channel = new NotificationChannel(
            CHANNEL, "Incoming calls", NotificationManager.IMPORTANCE_HIGH);
        channel.setDescription("Ringing for incoming Pairzee voice and video calls.");
        channel.setLockscreenVisibility(Notification.VISIBILITY_PRIVATE);
        channel.enableVibration(true);
        channel.setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
            new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build());
        manager.createNotificationChannel(channel);
    }

    /**
     * The intent creator must use immutable, call-ID-specific intents. The target
     * must verify that the same call is still ringing before accepting or declining.
     */
    static boolean show(Context context, UUID callId, long expiresAt, boolean video,
                        int icon, PendingIntent open, PendingIntent answer,
                        PendingIntent decline, PendingIntent fullScreen) {
        if (Build.VERSION.SDK_INT < 26 || callId == null || open == null || answer == null || decline == null || icon == 0) return false;
        long remaining = remainingRingMs(expiresAt, System.currentTimeMillis());
        if (remaining == 0L) return false;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager == null || !manager.areNotificationsEnabled()) return false;
        if (Build.VERSION.SDK_INT >= 33
            && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
              != PackageManager.PERMISSION_GRANTED) return false;
        prepareChannel(context);
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel channel = manager.getNotificationChannel(CHANNEL);
            if (channel == null || channel.getImportance() == NotificationManager.IMPORTANCE_NONE) return false;
        }

        boolean useCallStyle = Build.VERSION.SDK_INT >= 31 && fullScreen != null
            && (Build.VERSION.SDK_INT < 34 || manager.canUseFullScreenIntent());
        try {
            manager.notify(tag(callId), RING_ID,
                build(context, remaining, video, icon, open, answer, decline, fullScreen, useCallStyle));
            return true;
        } catch (IllegalArgumentException | SecurityException rejected) {
            // The permission may change, or the device may reject this CallStyle.
            // Preserve the actionable notification, ringtone and deadline without it.
            if (fullScreen == null) return false;
            long fallbackRemaining = remainingRingMs(expiresAt, System.currentTimeMillis());
            if (fallbackRemaining == 0L) return false;
            try {
                manager.notify(tag(callId), RING_ID,
                    build(context, fallbackRemaining, video, icon, open, answer, decline, null, false));
                return true;
            } catch (IllegalArgumentException | SecurityException fallbackRejected) {
                return false;
            }
        }
    }

    private static Notification build(Context context, long remaining, boolean video,
                                      int icon, PendingIntent open, PendingIntent answer,
                                      PendingIntent decline, PendingIntent fullScreen, boolean useCallStyle) {
        String label = video ? "Incoming Pairzee video call" : "Incoming Pairzee voice call";
        Notification.Builder b = new Notification.Builder(context, CHANNEL).setTimeoutAfter(remaining);
        b.setContentTitle(label).setContentText("Answer or decline")
            .setSmallIcon(icon).setCategory(Notification.CATEGORY_CALL)
            .setContentIntent(open).setOngoing(true)
            .setOnlyAlertOnce(true).setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PRIVATE);
        // Android otherwise requires a foreground service or user-initiated
        // job to post CallStyle. Neither owns this notification.
        if (Build.VERSION.SDK_INT >= 31 && useCallStyle) {
            Person caller = new Person.Builder().setName("Pairzee").setImportant(true).build();
            b.setStyle(Notification.CallStyle.forIncomingCall(caller, decline, answer)
                .setIsVideo(video));
        } else {
            b.addAction(new Notification.Action.Builder(
                android.R.drawable.ic_menu_close_clear_cancel, "Decline", decline).build());
            b.addAction(new Notification.Action.Builder(
                android.R.drawable.sym_action_call, "Answer", answer).build());
        }
        // Even when access is denied, let Android handle a requested full-screen
        // intent as an urgent heads-up. It will not open the activity without access.
        if (fullScreen != null) b.setFullScreenIntent(fullScreen, true);
        Notification card = b.build();
        card.flags |= Notification.FLAG_INSISTENT;
        return card;
    }

    static void dismiss(Context context, UUID callId) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager != null && callId != null) manager.cancel(tag(callId), RING_ID);
    }

    private static String tag(UUID callId) {
        return "pairzee-ring:" + callId;
    }
}

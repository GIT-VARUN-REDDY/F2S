package app.pairzee.pairzee

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/** A notification-backed foreground lease for an already accepted call. */
class ActiveCallService : Service() {
    private var activeId: Int? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || !intent.hasExtra(ID)) {
            if (activeId == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        val id = intent.getIntExtra(ID, 0)
        if (intent.action == END) {
            if (activeId == id) ActiveCallHost.requestHangUp(id)
            return START_NOT_STICKY
        }
        val video = ActiveCallHost.expectedVideo(id)
        if (video == null) {
            if (activeId == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        activeId = id
        try {
            val card = notification(id, video)
            if (Build.VERSION.SDK_INT >= 30) {
                val types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE or
                    (if (video) ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA else 0)
                startForeground(NOTIFICATION_ID, card, types)
            } else {
                startForeground(NOTIFICATION_ID, card)
            }
            ActiveCallHost.started(id)
        } catch (_: RuntimeException) {
            ActiveCallHost.failed(applicationContext, id)
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    private fun notification(id: Int, video: Boolean): Notification {
        val manager = requireNotNull(getSystemService(NotificationManager::class.java))
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(NOTIFICATION_CHANNEL, "Ongoing calls", NotificationManager.IMPORTANCE_LOW),
            )
            check(manager.getNotificationChannel(NOTIFICATION_CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
            Notification.Builder(this, NOTIFICATION_CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(
                this, id, it.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }
        val end = endIntent(this, id)
        builder.setSmallIcon(R.drawable.ic_pairzee_notification)
            .setContentTitle(if (video) "Pairzee video call in progress" else "Pairzee voice call in progress")
            .setContentText("Tap to return to the call")
            .setOngoing(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_CALL)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(open)
            .setOnlyAlertOnce(true)
        // Android 14 permits swiping generic ongoing notifications away.
        // Ongoing CallStyle is the platform-supported exception for a live call.
        if (Build.VERSION.SDK_INT >= 31) {
            val participant = Person.Builder().setName("Your Pairzee partner").build()
            builder.setStyle(Notification.CallStyle.forOngoingCall(participant, end)
                .setIsVideo(video))
        } else {
            builder.addAction(Notification.Action.Builder(
                android.R.drawable.ic_menu_close_clear_cancel, "End call", end,
            ).build())
        }
        return builder.build()
    }

    override fun onDestroy() {
        val ended = activeId
        activeId = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        if (ended != null) ActiveCallHost.serviceDestroyed(ended)
        super.onDestroy()
    }

    companion object {
        internal fun endIntent(context: android.content.Context, id: Int): PendingIntent =
            PendingIntent.getService(
                context, id, Intent(context, ActiveCallService::class.java).setAction(END).putExtra(ID, id),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        const val ID = "active_call_id"
        private const val END = "app.pairzee.pairzee.ACTIVE_CALL_END"
        private const val NOTIFICATION_ID = 402
        private const val NOTIFICATION_CHANNEL = "pairzee_ongoing_calls"
    }
}

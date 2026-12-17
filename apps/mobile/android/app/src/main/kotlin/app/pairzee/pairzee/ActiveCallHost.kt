package app.pairzee.pairzee

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Keeps the actual Flutter/WebRTC engine while an authorized active-call service
 * is running. All methods run on the Android main thread. Nothing is persisted
 * or relaunched from a killed process.
 */
internal object ActiveCallHost {
    private const val CHANNEL = "app.pairzee/active_call"
    private val main = Handler(Looper.getMainLooper())
    private var activity: WeakReference<MainActivity>? = null
    private var attachedEngine: FlutterEngine? = null

    private class Lease(
        val engine: FlutterEngine,
        val id: Int,
        val video: Boolean,
        val channel: MethodChannel,
        var result: MethodChannel.Result?,
    ) {
        var started = false
        var stopModeObserver: (() -> Unit)? = null
    }

    private var lease: Lease? = null

    fun engineForReturn(): FlutterEngine? = lease?.engine

    fun retain(engine: FlutterEngine?): Boolean = engine != null && lease?.engine === engine

    fun bind(host: MainActivity, engine: FlutterEngine) {
        activity = WeakReference(host)
        attachedEngine = engine
        host.updateCallPictureInPicture(startedId(host))
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        val context = host.applicationContext
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Int>("id")
            when (call.method) {
                "start" -> {
                    val current = activity?.get()
                    val video = call.argument<Boolean>("video") == true
                    if (id == null || current == null || attachedEngine !== engine ||
                        !current.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) ||
                        current.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED ||
                        (video && current.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED)
                    ) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val existing = lease
                    if (existing != null) {
                        result.success(existing.engine === engine && existing.id == id && existing.started)
                        return@setMethodCallHandler
                    }
                    // Android still allows foreground call service and PiP
                    // when the user has declined notification drawer access.
                    val next = Lease(engine, id, video, channel, result)
                    lease = next
                    try {
                        val intent = Intent(context, ActiveCallService::class.java).putExtra(ActiveCallService.ID, id)
                        if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
                        else context.startService(intent)
                        main.postDelayed({
                            if (lease === next && !next.started) end(context, next)
                        }, 3_000)
                    } catch (_: RuntimeException) {
                        end(context, next)
                    }
                }
                "background" -> {
                    val current = lease
                    val currentActivity = activity?.get()
                    result.success(current != null && currentActivity != null &&
                        current.engine === engine && current.id == id && current.started &&
                        currentActivity.backgroundActiveCall(current.id))
                }
                "stop" -> {
                    val current = lease
                    if (current != null && id == current.id && current.engine === engine) {
                        end(context, current)
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun unbind(host: MainActivity, engine: FlutterEngine) {
        if (activity?.get() !== host || attachedEngine !== engine) return
        pictureInPictureChanged(host, false)
        activity = null
        attachedEngine = null
    }

    fun startedId(host: MainActivity): Int? = lease?.takeIf {
        activity?.get() === host && it.engine === attachedEngine && it.started
    }?.id

    fun pictureInPictureChanged(host: MainActivity, active: Boolean) {
        val current = lease?.takeIf { it.id == startedId(host) } ?: return
        current.channel.invokeMethod("pictureInPictureChanged", mapOf("id" to current.id, "active" to active))
    }

    fun expectedVideo(id: Int): Boolean? = lease?.takeIf { it.id == id }?.video

    fun started(context: Context, id: Int) {
        val current = lease?.takeIf { it.id == id } ?: return
        current.started = true
        activity?.get()?.updateCallPictureInPicture(id)
        current.result?.success(true)
        current.result = null
        if (Build.VERSION.SDK_INT >= 31) observeCarrierAudioMode(context, current)
    }

    @android.annotation.TargetApi(31)
    private fun observeCarrierAudioMode(context: Context, current: Lease) {
        val audio = context.getSystemService(AudioManager::class.java) ?: return
        var last = false
        val listener = AudioManager.OnModeChangedListener { mode ->
            // MODE_RINGTONE and ordinary VoIP/ducking are not accepted carrier calls.
            val held = mode == AudioManager.MODE_IN_CALL
            if (lease === current && held != last) {
                last = held
                current.channel.invokeMethod("systemHoldChanged", mapOf("id" to current.id, "held" to held))
            }
        }
        try {
            audio.addOnModeChangedListener(context.mainExecutor, listener)
            current.stopModeObserver = {
                try { audio.removeOnModeChangedListener(listener) } catch (_: RuntimeException) { }
            }
            listener.onModeChanged(audio.mode)
        } catch (_: RuntimeException) {
            current.stopModeObserver?.invoke()
            current.stopModeObserver = null
        }
    }

    fun failed(context: Context, id: Int) {
        val current = lease?.takeIf { it.id == id } ?: return
        end(context, current)
    }

    fun requestHangUp(id: Int) {
        val current = lease?.takeIf { it.id == id && it.started } ?: return
        current.channel.invokeMethod("hangUp", mapOf("id" to id))
    }

    fun serviceDestroyed(id: Int) {
        val current = lease?.takeIf { it.id == id } ?: return
        lease = null
        current.stopModeObserver?.invoke()
        current.stopModeObserver = null
        activity?.get()?.updateCallPictureInPicture(null)
        current.result?.success(false)
        current.result = null
        if (current.started) current.channel.invokeMethod("serviceLost", mapOf("id" to id))
        destroyIfDetached(current)
    }

    private fun end(context: Context, current: Lease) {
        if (lease !== current) return
        lease = null
        current.stopModeObserver?.invoke()
        current.stopModeObserver = null
        activity?.get()?.updateCallPictureInPicture(null)
        current.result?.success(false)
        current.result = null
        context.stopService(Intent(context, ActiveCallService::class.java))
        destroyIfDetached(current)
    }

    private fun destroyIfDetached(finished: Lease) {
        if (attachedEngine === finished.engine) return
        // Leave the platform-channel turn first. Dart also disposes the call's
        // tracks; engine teardown independently releases WebRTC afterward.
        main.post {
            if (attachedEngine !== finished.engine && lease?.engine !== finished.engine) {
                finished.engine.destroy()
            }
        }
    }
}

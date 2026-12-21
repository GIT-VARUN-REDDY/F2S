package app.pairzee.pairzee

import android.app.Notification
import android.app.NotificationManager
import android.app.PictureInPictureParams
import android.app.PictureInPictureUiState
import android.app.RemoteAction
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Bundle
import android.os.Build
import android.os.Debug
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private val channelName = "app.pairzee/security"
    private val foregroundClearChannels = setOf(
        "messages", "pair_requests", "reactions", "games", "general",
        "fcm_fallback_notification_channel",
    )
    private var pipCallId: Int? = null
    private val appUpdates by lazy { PairzeeUpdateDownload(applicationContext) }
    private var preparingUpdateInstaller = false

    private var pendingYouTubeShare: String? = null
    private var youtubeShareChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        acceptYouTubeShare(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        acceptYouTubeShare(intent)
    }

    private fun acceptYouTubeShare(incoming: Intent?) {
        if (incoming?.action != Intent.ACTION_SEND || incoming.type != "text/plain") return
        val sharedText = try {
            incoming.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        } catch (_: RuntimeException) {
            null
        }
        // A recreated activity must not prompt again for the same external intent.
        incoming.removeExtra(Intent.EXTRA_TEXT)
        val canonicalUrl = YouTubeShareUrl.parse(sharedText) ?: return
        pendingYouTubeShare = canonicalUrl
        youtubeShareChannel?.invokeMethod("available", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ActiveCallHost.bind(this, flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.pairzee/city")
            .setMethodCallHandler { call, result ->
                DeviceCityGeocoder.handle(applicationContext, call, result)
            }
        youtubeShareChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "app.pairzee/youtube_share",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "takePending") {
                    val pending = pendingYouTubeShare
                    pendingYouTubeShare = null
                    result.success(pending)
                } else {
                    result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "inspectIntegrity" -> {
                    val isDebuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
                    val isDebugger = Debug.isDebuggerConnected() || Debug.waitingForDebugger()
                    val sig = currentSignatureSha256()
                    val rooted = hasRootArtifacts()
                    result.success(
                        mapOf(
                            "isDebuggable" to isDebuggable,
                            "isDebugger" to isDebugger,
                            "signingSha256" to sig,
                            "hasRootSignals" to rooted,
                        ),
                    )
                }
                "setSecureScreen" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        updateCallPictureInPicture(ActiveCallHost.startedId(this))
                    }
                    result.success(true)
                }
                "getAppVersion" -> {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else @Suppress("DEPRECATION") info.versionCode.toLong()
                    result.success(mapOf("versionName" to (info.versionName ?: "1.0.0"), "versionCode" to code, "packageName" to packageName))
                }
                "canRequestPackageInstalls" -> {
                    val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        packageManager.canRequestPackageInstalls()
                    } else {
                        true
                    }
                    result.success(allowed)
                }
                "openInstallPermissionSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName"),
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                    }
                    result.success(true)
                }
                "startUpdateDownload" -> {
                    try {
                        val version = call.argument<String>("version").orEmpty()
                        val url = call.argument<String>("url").orEmpty()
                        val expectedBytes = call.argument<Number>("expectedBytes")?.toLong()
                        result.success(
                            if (preparingUpdateInstaller) appUpdates.snapshot()
                            else appUpdates.start(version, url, expectedBytes),
                        )
                    } catch (_: Exception) {
                        result.error("UPDATE_START_FAILED", "Could not start downloading the update.", null)
                    }
                }
                "getUpdateDownload" -> {
                    try {
                        val snapshot = appUpdates.snapshot()
                        val installed = packageManager.getPackageInfo(packageName, 0)
                        if (snapshot["version"] == installed.versionName?.substringBefore('+')) {
                            appUpdates.forget()
                            result.success(mapOf("state" to "idle"))
                        } else {
                            result.success(snapshot)
                        }
                    } catch (_: Exception) {
                        result.error("UPDATE_STATUS_FAILED", "Couldn't check the update download.", null)
                    }
                }
                "installDownloadedUpdate" -> {
                    val expected = call.argument<String>("expectedSha256").orEmpty().lowercase()
                    val explicit = call.argument<Boolean>("explicit") == true
                    try {
                        openDownloadedUpdate(expected, explicit, result)
                    } catch (_: Exception) {
                        result.error("UPDATE_INSTALL_FAILED", "Could not open Android's installer.", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun canShowUpdateInstaller(): Boolean =
        hasWindowFocus() && !isFinishing && !isDestroyed && ActiveCallHost.startedId(this) == null &&
            (!supportsCallPictureInPicture() || !isInPictureInPictureMode)

    private fun openDownloadedUpdate(expected: String, explicit: Boolean, result: MethodChannel.Result) {
        val id = appUpdates.finishedJob(explicit)
        if (id == null) {
            result.success("notReady")
            return
        }
        if (preparingUpdateInstaller || !canShowUpdateInstaller()) {
            result.success("deferred")
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            result.success("needsPermission")
            return
        }
        val expectedVersion = appUpdates.snapshot()["version"] as? String
        preparingUpdateInstaller = true
        Thread({
            val candidate = runCatching {
                val file = appUpdates.preparePrivateInstaller(id)
                val archive = packageManager.getPackageArchiveInfo(file.absolutePath, 0)
                val installed = packageManager.getPackageInfo(packageName, 0)
                val currentCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) installed.longVersionCode
                    else @Suppress("DEPRECATION") installed.versionCode.toLong()
                val nextCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) archive?.longVersionCode
                    else @Suppress("DEPRECATION") archive?.versionCode?.toLong()
                when {
                    archive?.packageName == packageName && nextCode != null && nextCode <= currentCode ->
                        "upToDate" to null
                    archive?.packageName != packageName || nextCode == null ||
                        expectedVersion == null || archive.versionName?.substringBefore('+') != expectedVersion ||
                        !Regex("[a-f0-9]{64}").matches(expected) || expected != currentSignatureSha256() ||
                        expected != archiveSignatureSha256(file.absolutePath) -> "rejected" to null
                    else -> "verified" to file
                }
            }
            runOnUiThread {
                try {
                    if (!appUpdates.isCurrent(id) || !canShowUpdateInstaller()) {
                        result.success("deferred")
                        return@runOnUiThread
                    }
                    val (status, file) = candidate.getOrThrow()
                    if (file == null) {
                        appUpdates.forget()
                        result.success(status)
                        return@runOnUiThread
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                        result.success("needsPermission")
                        return@runOnUiThread
                    }
                    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(intent)
                    appUpdates.setOffered(id)
                    result.success("offered")
                } catch (_: Exception) {
                    result.error("UPDATE_INSTALL_FAILED", "Could not open Android's installer.", null)
                } finally {
                    preparingUpdateInstaller = false
                }
            }
        }, "pairzee-update-verify").start()
    }

    private fun supportsCallPictureInPicture(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    // Eligibility is granted by the running call service, not by a UI tap or
    // incoming ring. A secure screen must not appear above other apps.
    internal fun updateCallPictureInPicture(id: Int?) {
        if (!supportsCallPictureInPicture()) return
        val secure = window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE != 0
        pipCallId = id?.takeUnless { secure }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                setPictureInPictureParams(callPictureInPictureParams())
            } catch (_: RuntimeException) {
                // The OS or user's settings may disallow PiP.
            }
        }
        if (pipCallId == null && isInPictureInPictureMode) {
            // Android has no exit-PiP API. Close this floating activity rather
            // than display Pair Space or another private screen after hangup.
            hideAndCloseCallPictureInPicture()
        }
    }

    private fun hideAndCloseCallPictureInPicture() {
        // Close without a frame of the normal signed-in shell in the float.
        window.decorView.alpha = 0f
        finish()
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.O)
    private fun callPictureInPictureParams(): PictureInPictureParams {
        val action = pipCallId?.let { id ->
            val icon = Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel)
            RemoteAction(icon, "End call", "End Pairzee call", ActiveCallService.endIntent(this, id))
        }
        return CallPipParams.build(action)
    }

    /** Android Back from our already-minimized call. Never ends the call. */
    internal fun backgroundActiveCall(id: Int): Boolean {
        if (ActiveCallHost.startedId(this) != id || isFinishing) return false
        if (supportsCallPictureInPicture() && pipCallId == id && !isInPictureInPictureMode) {
            ActiveCallHost.pictureInPictureChanged(this, true)
            val entered = try {
                enterPictureInPictureMode(callPictureInPictureParams())
            } catch (_: RuntimeException) {
                false
            }
            if (entered) return true
            ActiveCallHost.pictureInPictureChanged(this, false)
        }
        return moveTaskToBack(true)
    }

    override fun onResume() {
        super.onResume()
        if (!isInPictureInPictureMode) clearRegularTrayNotifications()
        // An OEM or user setting can decline the leave gesture. Restore the
        // foreground view once that normal activity is resumed.
        if (supportsCallPictureInPicture() && !isInPictureInPictureMode) {
            ActiveCallHost.pictureInPictureChanged(this, false)
        }
    }

    private fun clearRegularTrayNotifications() {
        // The Android tray and the unread inbox are separate. Cancel only our
        // ordinary push channels, including Android-rendered FCM pushes.
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val persistentFlags = Notification.FLAG_ONGOING_EVENT or
            Notification.FLAG_NO_CLEAR or Notification.FLAG_FOREGROUND_SERVICE
        for (entry in manager.activeNotifications) {
            val notice = entry.notification
            val regularChannel = if (Build.VERSION.SDK_INT >= 26) {
                notice.channelId in foregroundClearChannels
            } else {
                // Channels do not exist on Android 7. Native call notices use
                // CATEGORY_CALL; retain anything persistent as an extra guard.
                true
            }
            if (regularChannel && notice.category != Notification.CATEGORY_CALL &&
                (notice.flags and persistentFlags) == 0) {
                manager.cancel(entry.tag, entry.id)
            }
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (!supportsCallPictureInPicture() || pipCallId == null ||
            isInPictureInPictureMode || isFinishing
        ) return

        // API 35 supplies a dedicated transition callback. Before then,
        // prepare the call-only tile early so background screens do not peek.
        if (Build.VERSION.SDK_INT <= 34) ActiveCallHost.pictureInPictureChanged(this, true)
        if (Build.VERSION.SDK_INT in 26..30) {
            val entered = try {
                enterPictureInPictureMode(callPictureInPictureParams())
            } catch (_: RuntimeException) {
                false
            }
            if (!entered) ActiveCallHost.pictureInPictureChanged(this, false)
        }
    }

    override fun onPictureInPictureUiStateChanged(pipState: PictureInPictureUiState) {
        super.onPictureInPictureUiStateChanged(pipState)
        if (Build.VERSION.SDK_INT >= 35 && pipState.isTransitioningToPip && pipCallId != null) {
            ActiveCallHost.pictureInPictureChanged(this, true)
        }
    }

    override fun onPictureInPictureModeChanged(inPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(inPictureInPictureMode, newConfig)
        if (inPictureInPictureMode && pipCallId == null) {
            hideAndCloseCallPictureInPicture()
            return
        }
        ActiveCallHost.pictureInPictureChanged(this, inPictureInPictureMode)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        ActiveCallHost.engineForReturn()

    override fun shouldDestroyEngineWithHost(): Boolean =
        !ActiveCallHost.retain(flutterEngine)

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        youtubeShareChannel?.setMethodCallHandler(null)
        youtubeShareChannel = null
        ActiveCallHost.unbind(this, flutterEngine)
        // Clear the old activity's handlers when reusing its Flutter engine.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun currentSignatureSha256(): String {
        return try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
            }
            val bytes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.signingInfo?.apkContentsSigners?.firstOrNull()?.toByteArray()
            } else {
                @Suppress("DEPRECATION")
                info.signatures?.firstOrNull()?.toByteArray()
            } ?: return ""
            val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
            digest.joinToString("") { "%02x".format(it) }
        } catch (_: Exception) {
            ""
        }
    }

    private fun archiveSignatureSha256(apkPath: String): String {
        return try {
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                PackageManager.GET_SIGNING_CERTIFICATES
            } else {
                @Suppress("DEPRECATION")
                PackageManager.GET_SIGNATURES
            }
            val info = packageManager.getPackageArchiveInfo(apkPath, flags) ?: return ""
            val bytes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.signingInfo?.apkContentsSigners?.firstOrNull()?.toByteArray()
            } else {
                @Suppress("DEPRECATION")
                info.signatures?.firstOrNull()?.toByteArray()
            } ?: return ""
            val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
            digest.joinToString("") { "%02x".format(it) }
        } catch (_: Exception) {
            ""
        }
    }

    private fun hasRootArtifacts(): Boolean {
        val paths = arrayOf(
            "/system/bin/su",
            "/system/xbin/su",
            "/sbin/su",
            "/system/app/Superuser.apk",
            "/data/local/bin/su",
            "/data/local/xbin/su",
            "/system/bin/.ext/.su",
            "/system/usr/we-need-root/su",
            "/cache/su",
        )
        return paths.any { File(it).exists() }
    }
}

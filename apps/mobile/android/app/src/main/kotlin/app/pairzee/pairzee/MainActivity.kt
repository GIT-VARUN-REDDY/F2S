package app.pairzee.pairzee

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
    private var pipCallId: Int? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ActiveCallHost.bind(this, flutterEngine)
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
                "installApk" -> {
                    val path = call.argument<String>("path")
                    val expectedSha = call.argument<String>("expectedSha256")?.lowercase()
                    if (path.isNullOrBlank()) {
                        result.error("BAD_ARGS", "Missing APK path", null)
                        return@setMethodCallHandler
                    }
                    val file = File(path)
                    if (!file.exists()) {
                        result.error("NOT_FOUND", "Update file not found", null)
                        return@setMethodCallHandler
                    }
                    if (!expectedSha.isNullOrBlank()) {
                        val apkSha = archiveSignatureSha256(file.absolutePath)
                        if (apkSha != expectedSha) {
                            file.delete()
                            result.error("BAD_SIG", "Update signature verification failed.", null)
                            return@setMethodCallHandler
                        }
                    }
                    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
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

    override fun onResume() {
        super.onResume()
        // An OEM or user setting can decline the leave gesture. Restore the
        // foreground view once that normal activity is resumed.
        if (supportsCallPictureInPicture() && !isInPictureInPictureMode) {
            ActiveCallHost.pictureInPictureChanged(this, false)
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

package app.pairzee.pairzee

import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Environment
import java.io.File
import java.net.URI

/** The platform owns and persists the transfer, not an Activity or Flutter widget. */
internal class PairzeeUpdateDownload(context: Context) {
    private val app = context.applicationContext
    private val manager = app.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
    private val prefs = app.getSharedPreferences("pairzee_update_download", Context.MODE_PRIVATE)

    fun start(version: String, url: String, expectedBytes: Long?): Map<String, Any> {
        require(validSource(version, url, app.packageName)) { "This is not an official Pairzee update." }
        val current = snapshot()
        if (current["version"] == version && current["state"] in setOf("running", "paused", "ready", "offered")) {
            return current
        }
        val id = prefs.getLong("id", -1)
        if (id >= 0) {
            manager.remove(id)
            privateInstaller(id).delete()
        }
        val previous = downloadFile() ?: error("Download storage is unavailable.")
        if (previous.exists() && !previous.delete()) error("Unable to clear a previous download.")
        val directory = previous.parentFile ?: error("Download storage is unavailable.")
        if (!directory.isDirectory && !directory.mkdirs()) error("Download storage is unavailable.")
        val request = DownloadManager.Request(Uri.parse(url))
            .setTitle("Pairzee update")
            .setDescription("Downloading Pairzee $version")
            .setMimeType("application/vnd.android.package-archive")
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
            .setAllowedOverRoaming(false)
            .setDestinationInExternalFilesDir(app, Environment.DIRECTORY_DOWNLOADS, RELATIVE_PATH)
        val next = manager.enqueue(request)
        val total = expectedBytes?.takeIf { it > 0 } ?: 0L
        if (!prefs.edit().putLong("id", next).putString("version", version)
                .putLong("expectedBytes", total).remove("offered").commit()) {
            manager.remove(next)
            error("Could not save the update download.")
        }
        return mapOf("state" to "running", "version" to version, "id" to next,
            "received" to 0L, "total" to total, "detail" to "connecting")
    }

    fun snapshot(): Map<String, Any> {
        val id = prefs.getLong("id", -1)
        val version = prefs.getString("version", null) ?: return mapOf("state" to "idle")
        if (id < 0) return mapOf("state" to "idle")
        val base = mapOf("id" to id, "version" to version)
        manager.query(DownloadManager.Query().setFilterById(id))?.use { result ->
            if (!result.moveToFirst()) return base + ("state" to "failed")
            val status = result.getInt(result.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val reason = result.getInt(result.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))
            val received = result.getLong(result.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
                .coerceAtLeast(0L)
            val reported = result.getLong(result.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            val total = if (reported > 0L) reported else prefs.getLong("expectedBytes", 0L)
            val progress = base + mapOf("received" to received, "total" to total)
            return when (status) {
                DownloadManager.STATUS_SUCCESSFUL -> {
                    if (downloadFile()?.isFile != true) progress + mapOf("state" to "failed", "detail" to "missing")
                    else progress + ("state" to if (prefs.getLong("offered", -1) == id) "offered" else "ready")
                }
                DownloadManager.STATUS_FAILED -> progress + mapOf(
                    "state" to "failed",
                    "detail" to when (reason) {
                        DownloadManager.ERROR_INSUFFICIENT_SPACE -> "storage"
                        DownloadManager.ERROR_CANNOT_RESUME -> "resume"
                        else -> "transfer"
                    },
                )
                DownloadManager.STATUS_PAUSED -> progress + mapOf(
                    "state" to "paused",
                    "detail" to when (reason) {
                        DownloadManager.PAUSED_WAITING_FOR_NETWORK -> "network"
                        DownloadManager.PAUSED_QUEUED_FOR_WIFI -> "wifi"
                        else -> "retrying"
                    },
                )
                else -> progress + mapOf("state" to "running",
                    "detail" to if (status == DownloadManager.STATUS_PENDING) "connecting" else "downloading")
            }
        }
        return base + ("state" to "failed")
    }

    fun finishedJob(explicit: Boolean): Long? {
        val info = snapshot()
        val state = info["state"]
        return if (state == "ready" || explicit && state == "offered") info["id"] as? Long else null
    }

    fun isCurrent(id: Long): Boolean = prefs.getLong("id", -1) == id

    fun setOffered(id: Long) {
        if (isCurrent(id)) prefs.edit().putLong("offered", id).apply()
    }

    // External app files can be writable on older Android versions. Verify a
    // private copy and give the installer only that exact copy.
    fun preparePrivateInstaller(id: Long): File {
        check(isCurrent(id)) { "Another download replaced this one." }
        val source = downloadFile()?.takeIf { it.isFile } ?: error("Installer file not found.")
        val target = privateInstaller(id)
        if (target.isFile) return target
        val directory = target.parentFile ?: error("Install storage unavailable.")
        if (!directory.isDirectory && !directory.mkdirs()) error("Install storage unavailable.")
        val temporary = File.createTempFile("pairzee-${id}-", ".part", directory)
        try {
            source.copyTo(temporary, overwrite = true)
            check(isCurrent(id) && temporary.renameTo(target)) { "Could not stage the installer." }
            return target
        } finally {
            temporary.delete()
        }
    }

    fun forget() {
        val id = prefs.getLong("id", -1)
        if (id >= 0) {
            manager.remove(id)
            privateInstaller(id).delete()
        }
        downloadFile()?.delete()
        prefs.edit().clear().apply()
    }

    private fun privateInstaller(id: Long): File = File(app.cacheDir, "updates/pairzee-$id.apk")

    private fun downloadFile(): File? =
        app.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)?.let { File(it, RELATIVE_PATH) }

    companion object {
        private const val RELATIVE_PATH = "pairzee-updates/pairzee-update.apk"

        internal fun validSource(version: String, source: String, packageName: String): Boolean {
            if (!Regex("""\d+\.\d+\.\d+(?:\+[0-9A-Za-z.-]+)?""").matches(version)) return false
            val uri = try { URI(source) } catch (_: Exception) { return false }
            if (uri.scheme != "https" || uri.host != "github.com" || uri.port != -1 ||
                uri.userInfo != null || uri.query != null || uri.fragment != null) return false
            val path = uri.rawPath.split('/')
            return path.size == 7 && path[1].equals("GIT-VARUN-REDDY", ignoreCase = true) &&
                path[2] == "pairzee-app" && path[3] == "releases" && path[4] == "download" &&
                when (packageName) {
                    "app.pairzee.pairzee" ->
                        (path[5] == "v$version" || path[5] == "V$version" || path[5] == version) &&
                            path[6] == "pairzee.apk"
                    "app.pairzee.pairzee.next" ->
                        Regex("""\d+\.\d+\.\d+""").matches(version) &&
                            path[5] == "v$version-fresh-install" &&
                            path[6] == "pairzee-$version-fresh-install.apk"
                    else -> false
                }
        }
    }
}

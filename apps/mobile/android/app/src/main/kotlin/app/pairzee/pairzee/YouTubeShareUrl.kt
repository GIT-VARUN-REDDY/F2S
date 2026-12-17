package app.pairzee.pairzee

import java.net.URI
import java.util.Locale

internal object YouTubeShareUrl {
    private const val maxTextLength = 4096
    private val url = Regex("""(?i)(?<![\w:/])https://[^\s<>"']+""")
    private val id = Regex("[A-Za-z0-9_-]{11}")
    private val longHosts = setOf("www.youtube.com", "youtube.com", "m.youtube.com", "music.youtube.com")
    private val videoRoutes = setOf("shorts", "live", "embed")

    fun parse(sharedText: String?): String? {
        if (sharedText.isNullOrBlank() || sharedText.length > maxTextLength) return null
        val ids = url.findAll(sharedText).mapNotNull { match ->
            videoId(match.value.trimEnd('.', ',', ';', ')', ']', '}'))
        }.distinct().take(2).toList()
        return ids.singleOrNull()?.let { "https://www.youtube.com/watch?v=$it" }
    }

    private fun videoId(raw: String): String? {
        val uri = try { URI(raw) } catch (_: Exception) { return null }
        if (!"https".equals(uri.scheme, ignoreCase = true) || uri.rawUserInfo != null ||
            uri.port != -1) return null
        val host = uri.host?.lowercase(Locale.ROOT) ?: return null
        val path = uri.rawPath.orEmpty()
        val parts = path.removePrefix("/").split('/')
        val candidate = when {
            host == "youtu.be" && parts.size == 1 -> parts[0]
            host in longHosts && path == "/watch" -> uri.rawQuery.orEmpty().split('&')
                .filter { it.substringBefore('=') == "v" }
                .singleOrNull()?.substringAfter('=', "")
            host in longHosts && parts.size == 2 && parts[0] in videoRoutes -> parts[1]
            else -> null
        }
        return candidate?.takeIf(id::matches)
    }
}

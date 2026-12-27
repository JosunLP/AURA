package app.aura.player

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.MediaBrowserCompat.MediaItem
import androidx.media.MediaBrowserServiceCompat
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

/** The engine outlives activities, and in a car there is none at all. */
fun FlutterEngine.addMediaLibrary() {
    if (!plugins.has(MediaLibrary::class.java)) plugins.add(MediaLibrary())
}

/**
 * The way into the library for Android Auto and other parts of the system. The service of the audio_service package
 * would show the library to every app on the device, so it is private, and this one checks who is asking.
 */
class CarLibrary : MediaBrowserServiceCompat() {
    private lateinit var player: MediaBrowserCompat
    private lateinit var channel: MethodChannel

    /** Several clients may ask for the same list at a time, while [player] only keeps one callback for each. */
    private val waiting = mutableMapOf<String, MutableList<Result<List<MediaItem>>>>()

    /** Lists somebody may still be looking at. */
    private val shown = mutableSetOf<String>()

    override fun onCreate() {
        super.onCreate()
        val engine = AudioServicePlugin.getFlutterEngine(this)
        engine.addMediaLibrary()
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "app.aura/car")
        channel.setMethodCallHandler { call, result ->
            if (call.method == "changed") {
                // Whoever still looks at a list asks for it again, which puts it back.
                val lists = shown.toList()
                shown.clear()
                lists.forEach(::notifyChildrenChanged)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        player = MediaBrowserCompat(
            this,
            ComponentName(this, AudioService::class.java),
            object : MediaBrowserCompat.ConnectionCallback() {
                override fun onConnected() = announce()
            },
            null,
        )
        player.connect()
    }

    /**
     * Clients are kept waiting for the token. Flutter holds back the message until Dart listens, which it does once it
     * is able to answer.
     */
    private fun announce() {
        channel.invokeMethod(
            "ready",
            null,
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (player.isConnected && sessionToken == null) sessionToken = player.sessionToken
                }

                override fun error(code: String, message: String?, details: Any?) = Unit

                override fun notImplemented() = Unit
            },
        )
    }

    override fun onDestroy() {
        channel.setMethodCallHandler(null)
        player.disconnect()
        super.onDestroy()
    }

    override fun onGetRoot(clientPackageName: String, clientUid: Int, rootHints: Bundle?): BrowserRoot? {
        // The system would like to show what was played last, even after a restart. Nobody has agreed to that.
        if (rootHints?.getBoolean(BrowserRoot.EXTRA_RECENT) == true) return null
        if (!mayBrowse(clientPackageName, clientUid)) return null
        return BrowserRoot(ROOT, Bundle().apply { putBoolean("android.media.browse.SEARCH_SUPPORTED", true) })
    }

    override fun onLoadChildren(parentId: String, result: Result<List<MediaItem>>) {
        result.detach()
        // The first list never changes, and asking for it starts a search for music.
        if (parentId != ROOT) shown += parentId
        waiting[parentId]?.let {
            it += result
            return
        }
        waiting[parentId] = mutableListOf(result)
        player.subscribe(
            parentId,
            object : MediaBrowserCompat.SubscriptionCallback() {
                override fun onChildrenLoaded(parentId: String, children: List<MediaItem>) = answer(parentId, children)

                override fun onError(parentId: String) = answer(parentId, emptyList())
            },
        )
    }

    private fun answer(parentId: String, children: List<MediaItem>) {
        val results = waiting.remove(parentId) ?: return
        player.unsubscribe(parentId)
        for (result in results) result.sendResult(children)
    }

    override fun onSearch(query: String, extras: Bundle?, result: Result<List<MediaItem>>) {
        result.detach()
        player.search(
            query,
            extras,
            object : MediaBrowserCompat.SearchCallback() {
                override fun onSearchResult(query: String, extras: Bundle?, items: List<MediaItem>) =
                    result.sendResult(items)

                override fun onError(query: String, extras: Bundle?) = result.sendResult(emptyList())
            },
        )
    }

    private companion object {
        const val ROOT = "root"
    }
}

/** Fingerprints Google publishes for this purpose, in the allowed_media_browser_callers.xml of its example player. */
private val trustedApps = mapOf(
    // Android Auto
    "com.google.android.projection.gearhead" to setOf(
        "fdb00c43dbde8b51cb312aa81d3b5fa17713adb94b28f598d77f8eb89daceedf",
        "1ca8dcc0bed3cbd872d2cb791200c0292ca9975768a82d676b8b424fb65b5295",
    ),
    // The assistant
    "com.google.android.googlequicksearchbox" to setOf(
        "f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83",
    ),
)

/** Whether an app may see the library: AURA itself, the system, and [trustedApps] if they are the real ones. */
fun Context.mayBrowse(packageName: String, uid: Int): Boolean {
    if (uid == Process.myUid() || uid == Process.SYSTEM_UID) return true
    val packages = packageManager
    // The name is only what the client claims.
    if (packages.getPackagesForUid(uid)?.contains(packageName) != true) return false
    return packages.checkPermission(Manifest.permission.MEDIA_CONTENT_CONTROL, packageName) ==
        PackageManager.PERMISSION_GRANTED ||
        packages.checkSignatures("android", packageName) == PackageManager.SIGNATURE_MATCH ||
        fingerprintOf(packageName) in trustedApps[packageName].orEmpty()
}

@Suppress("DEPRECATION") // The replacement does not exist before Android 9.
private fun Context.fingerprintOf(packageName: String): String? {
    val signers = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo?.apkContentsSigners
        } else {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures
        }
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }
    val certificate = signers?.singleOrNull()?.toByteArray() ?: return null
    return MessageDigest.getInstance("SHA-256").digest(certificate).joinToString("") { "%02x".format(it) }
}

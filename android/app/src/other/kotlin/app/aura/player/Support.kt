package app.aura.player

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The versions outside Google Play name a page for voluntary payments, which opens in the browser. The one for Google
 * Play must not lead to such a page, and has a class of its own instead of this one.
 */
class Support(@Suppress("UNUSED_PARAMETER") activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.aura/support").apply {
        setMethodCallHandler { call, result ->
            if (call.method == "way") result.success("https://ko-fi.com/JosunLP") else result.notImplemented()
        }
    }

    fun close() = channel.setMethodCallHandler(null)
}

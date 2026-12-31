package app.aura.player

import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** The fragment variant, because the system's question for fingerprint or face needs it. */
class MainActivity : AudioServiceFragmentActivity() {
    private var openedFiles: OpenedFiles? = null
    private var privacy: MethodChannel? = null
    private var screen: MethodChannel? = null
    private var support: Support? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // An activity that is restored or comes back from the list of recent apps still carries the file or shortcut
        // that has already been dealt with.
        if (savedInstanceState != null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) {
            intent = Intent(Intent.ACTION_MAIN).addFlags(intent.flags)
        }
        super.onCreate(savedInstanceState)
        hidePreview()
        openedFiles?.offer(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openedFiles?.offer(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.addMediaLibrary()
        openedFiles = OpenedFiles(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        support = Support(this, flutterEngine.dartExecutor.binaryMessenger)
        screen = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.aura/screen").apply {
            setMethodCallHandler(::onScreenCall)
        }
        privacy = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.aura/privacy").apply {
            setMethodCallHandler { call, result ->
                previewHidden = call.arguments as Boolean
                hidePreview()
                result.success(null)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        openedFiles?.close()
        openedFiles = null
        privacy?.setMethodCallHandler(null)
        privacy = null
        screen?.setMethodCallHandler(null)
        screen = null
        support?.close()
        support = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun onScreenCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canFloat" -> result.success(packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE))
            "float" -> {
                val (width, height) = call.arguments<List<Int>>()!!
                float(width, height)
                result.success(null)
            }
            "brightness" -> {
                val own = window.attributes.screenBrightness
                val system = Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128)
                result.success(if (own >= 0) own.toDouble() else system.coerceIn(0, 255) / 255.0)
            }
            "setBrightness" -> {
                window.attributes = window.attributes.apply {
                    screenBrightness = (call.arguments as Double?)?.toFloat()?.coerceAtLeast(0.01f)
                        ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** The system refuses shapes that are too long, and any at all if the user has forbidden it. */
    private fun float(width: Int, height: Int) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || width <= 0 || height <= 0) return
        val ratio = (width.toDouble() / height).coerceIn(0.42, 2.38)
        val shape = PictureInPictureParams.Builder().setAspectRatio(Rational((ratio * 1000).toInt(), 1000)).build()
        runCatching { enterPictureInPictureMode(shape) }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        screen?.invokeMethod("floating", isInPictureInPictureMode)
    }

    /** What the app switcher shows. Older systems can only do that by forbidding screenshots as well. */
    private fun hidePreview() {
        when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> setRecentsScreenshotEnabled(!previewHidden)
            previewHidden -> window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            else -> window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private companion object {
        /** Outlives the activity, as Dart does, which only reports changes. */
        var previewHidden = false
    }
}

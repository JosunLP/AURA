package app.aura.player

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The fragment variant, because the system's question for fingerprint or face needs it. */
class MainActivity : AudioServiceFragmentActivity() {
    private var openedFiles: OpenedFiles? = null
    private var privacy: MethodChannel? = null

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
        super.cleanUpFlutterEngine(flutterEngine)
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

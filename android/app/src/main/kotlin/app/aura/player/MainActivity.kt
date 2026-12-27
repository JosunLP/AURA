package app.aura.player

import android.content.Intent
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : AudioServiceActivity() {
    private var mediaLibrary: MediaLibrary? = null
    private var openedFiles: OpenedFiles? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A restored activity still carries the intent that has already been dealt with.
        if (savedInstanceState == null) openedFiles?.offer(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openedFiles?.offer(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        mediaLibrary = MediaLibrary(this, flutterEngine.dartExecutor.binaryMessenger)
        openedFiles = OpenedFiles(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        mediaLibrary?.close()
        mediaLibrary = null
        openedFiles?.close()
        openedFiles = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        mediaLibrary?.onPermissionResult(requestCode)
    }

    @Deprecated("Flutter's activity offers no other way")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        mediaLibrary?.onActivityResult(requestCode, resultCode)
    }
}

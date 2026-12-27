package app.aura.player

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.session.MediaControllerCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.MethodCall
import kotlin.math.max

/** What the widget shows. Nothing is stored: after a restart of the device it only offers to go on. */
data class NowPlaying(
    val title: String,
    val artist: String?,
    val playing: Boolean,
    /** Audiobooks and podcasts jump some seconds instead of to another file, as in the notification. */
    val spoken: Boolean,
    val cover: Bitmap?,
)

/** The player on the home screen. */
class PlayerWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        manager.updateAppWidget(ids, views(context, current))

    override fun onReceive(context: Context, intent: Intent) {
        val command = Command.entries.find { it.name == intent.action } ?: return super.onReceive(context, intent)
        Execution(context.applicationContext, command, goAsync()).start()
    }

    enum class Command { PLAY, PAUSE, PREVIOUS, NEXT, BACK, FORWARD }

    /** Reaches the player the way a car does, because the app may not be running. */
    private class Execution(context: Context, private val command: Command, private val result: PendingResult) {
        private val handler = Handler(Looper.getMainLooper())
        private var done = false
        private val browser: MediaBrowserCompat = MediaBrowserCompat(
            context,
            ComponentName(context, CarLibrary::class.java),
            object : MediaBrowserCompat.ConnectionCallback() {
                override fun onConnected() = execute(context)

                override fun onConnectionFailed() = finish()
            },
            null,
        )

        fun start() {
            handler.postDelayed(::finish, LONGEST_MS)
            browser.connect()
        }

        private fun execute(context: Context) {
            if (done) return
            val controller = MediaControllerCompat(context, browser.sessionToken)
            val controls = controller.transportControls
            when (command) {
                // Goes on with what was played last, or plays anything if there is nothing yet.
                Command.PLAY -> controls.playFromSearch("", null)
                Command.PAUSE -> controls.pause()
                Command.PREVIOUS -> controls.skipToPrevious()
                Command.NEXT -> controls.skipToNext()
                Command.BACK -> controls.rewind()
                Command.FORWARD -> controls.fastForward()
            }
            // The player ends with the connection, unless it plays by then.
            if (command == Command.PAUSE) return finish()
            handler.post(
                object : Runnable {
                    override fun run() {
                        if (done) return
                        if (controller.playbackState?.state == PlaybackStateCompat.STATE_PLAYING) return finish()
                        handler.postDelayed(this, 200)
                    }
                },
            )
        }

        private fun finish() {
            if (done) return
            done = true
            handler.removeCallbacksAndMessages(null)
            browser.disconnect()
            result.finish()
        }
    }

    companion object {
        /** The system allows a receiver ten seconds. */
        private const val LONGEST_MS = 9000L
        private const val COVER_PIXELS = 256

        var current: NowPlaying? = null
            private set

        /** Takes over what Dart reports. */
        fun show(context: Context, call: MethodCall) {
            val title = call.argument<String>("title")
            current = if (title == null) {
                null
            } else {
                NowPlaying(
                    title,
                    call.argument("artist"),
                    call.argument<Boolean>("playing") == true,
                    call.argument<Boolean>("spoken") == true,
                    call.argument<String>("cover")?.let(::loadCover),
                )
            }
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, PlayerWidget::class.java))
            if (ids.isNotEmpty()) manager.updateAppWidget(ids, views(context, current))
        }

        /** Widgets may only hand over small images. */
        private fun loadCover(path: String): Bitmap? {
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, options)
            val size = max(options.outWidth, options.outHeight)
            if (size <= 0) return null
            options.inJustDecodeBounds = false
            options.inSampleSize = max(1, size / COVER_PIXELS)
            val image = BitmapFactory.decodeFile(path, options) ?: return null
            val scale = COVER_PIXELS.toFloat() / max(image.width, image.height)
            if (scale >= 1) return image
            return Bitmap.createScaledBitmap(
                image,
                max(1, (image.width * scale).toInt()),
                max(1, (image.height * scale).toInt()),
                true,
            )
        }

        fun views(context: Context, state: NowPlaying?) = RemoteViews(context.packageName, R.layout.widget_player).apply {
            setTextViewText(R.id.widget_title, state?.title ?: "AURA")
            setTextViewText(R.id.widget_artist, state?.artist.orEmpty())
            setViewVisibility(R.id.widget_artist, if (state?.artist == null) View.GONE else View.VISIBLE)
            if (state?.cover == null) {
                setImageViewResource(R.id.widget_cover, R.drawable.widget_note)
            } else {
                setImageViewBitmap(R.id.widget_cover, state.cover)
            }

            fun button(id: Int, icon: Int, label: Int, command: Command) {
                setImageViewResource(id, icon)
                setContentDescription(id, context.getString(label))
                setOnClickPendingIntent(id, pending(context, command))
            }
            if (state?.playing == true) {
                button(R.id.widget_play, R.drawable.widget_pause, R.string.widget_pause, Command.PAUSE)
            } else {
                button(R.id.widget_play, R.drawable.widget_play, R.string.widget_play, Command.PLAY)
            }
            if (state?.spoken == true) {
                button(R.id.widget_previous, R.drawable.widget_back, R.string.widget_back, Command.BACK)
                button(R.id.widget_next, R.drawable.widget_forward, R.string.widget_forward, Command.FORWARD)
            } else {
                button(R.id.widget_previous, R.drawable.widget_previous, R.string.widget_previous, Command.PREVIOUS)
                button(R.id.widget_next, R.drawable.widget_next, R.string.widget_next, Command.NEXT)
            }
            // Without anything to play there is nothing to move in either.
            val steps = if (state == null) View.GONE else View.VISIBLE
            setViewVisibility(R.id.widget_previous, steps)
            setViewVisibility(R.id.widget_next, steps)
            setOnClickPendingIntent(
                android.R.id.background,
                PendingIntent.getActivity(
                    context,
                    0,
                    Intent(context, MainActivity::class.java)
                        .setAction(Intent.ACTION_MAIN)
                        .addCategory(Intent.CATEGORY_LAUNCHER),
                    PendingIntent.FLAG_IMMUTABLE,
                ),
            )
        }

        fun intent(context: Context, command: Command): Intent =
            Intent(context, PlayerWidget::class.java).setAction(command.name)

        private fun pending(context: Context, command: Command) =
            PendingIntent.getBroadcast(context, 0, intent(context, command), PendingIntent.FLAG_IMMUTABLE)
    }
}

package app.aura.player

import android.Manifest
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Process
import android.provider.MediaStore
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.MediaBrowserCompat.MediaItem
import android.support.v4.media.session.MediaControllerCompat
import android.support.v4.media.session.PlaybackStateCompat
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Uses the library the way a car does: without the app ever having been opened. */
@RunWith(AndroidJUnit4::class)
class CarLibraryTest {
    @get:Rule
    val access: GrantPermissionRule = GrantPermissionRule.grant(Manifest.permission.READ_MEDIA_AUDIO)

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    @Test
    fun aCarFindsAndPlaysMusic() {
        val song = addSong("Testton")
        val connected = CountDownLatch(1)
        lateinit var browser: MediaBrowserCompat
        onMainThread {
            browser = MediaBrowserCompat(
                context,
                ComponentName(context, CarLibrary::class.java),
                object : MediaBrowserCompat.ConnectionCallback() {
                    override fun onConnected() = connected.countDown()
                },
                null,
            )
            browser.connect()
        }
        try {
            assertTrue("the library answers", connected.await(60, TimeUnit.SECONDS))

            val areas = browser.children(browser.root)
            assertEquals(4, areas.size)
            assertTrue(areas.all { it.isBrowsable && !it.description.title.isNullOrEmpty() })

            val songs = eventually("the song is found") {
                browser.children("songs").filter { it.description.title == "Testton" }.ifEmpty { null }
            }
            assertTrue(songs.single().isPlayable)

            val controller = MediaControllerCompat(context, browser.sessionToken)
            controller.transportControls.playFromMediaId(songs.single().mediaId, null)
            eventually("the song plays") {
                controller.playbackState?.takeIf { it.state == PlaybackStateCompat.STATE_PLAYING }
            }
            assertEquals("Testton", controller.metadata.description.title)
            controller.transportControls.pause()
            eventually("the song stops") {
                controller.playbackState?.takeIf { it.state == PlaybackStateCompat.STATE_PAUSED }
            }
        } finally {
            onMainThread { browser.disconnect() }
            context.contentResolver.delete(song, null, null)
        }
    }

    @Test
    fun otherAppsAreRefused() {
        val outcome = LinkedBlockingQueue<Int>()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                outcome += resultCode
            }
        }
        val request = Intent()
            .setComponent(ComponentName(instrumentation.context.packageName, ForeignApp::class.java.name))
            .addFlags(Intent.FLAG_INCLUDE_STOPPED_PACKAGES or Intent.FLAG_RECEIVER_FOREGROUND)
        context.sendOrderedBroadcast(request, null, receiver, null, 0, null, null)
        assertEquals(ForeignApp.REFUSED, outcome.poll(60, TimeUnit.SECONDS))
    }

    @Test
    fun aNameAloneIsNotEnough() {
        val test = instrumentation.context.packageName
        val uid = context.packageManager.getPackageUid(test, 0)
        assertTrue(uid != Process.myUid())
        assertFalse(context.mayBrowse(test, uid))
        assertFalse(context.mayBrowse("com.google.android.projection.gearhead", uid))
        assertFalse(context.mayBrowse("com.android.systemui", uid))
        assertTrue(
            context.mayBrowse("com.android.systemui", context.packageManager.getPackageUid("com.android.systemui", 0)),
        )
    }

    private fun onMainThread(action: () -> Unit) = instrumentation.runOnMainSync(action)

    private fun <T : Any> eventually(what: String, find: () -> T?): T {
        repeat(120) {
            find()?.let { return it }
            Thread.sleep(500)
        }
        throw AssertionError("Not within a minute: $what")
    }

    private fun MediaBrowserCompat.children(id: String): List<MediaItem> {
        val answer = LinkedBlockingQueue<List<MediaItem>>()
        onMainThread {
            subscribe(
                id,
                object : MediaBrowserCompat.SubscriptionCallback() {
                    override fun onChildrenLoaded(parentId: String, children: List<MediaItem>) {
                        answer += children
                    }
                },
            )
        }
        val children = answer.poll(30, TimeUnit.SECONDS)
        onMainThread { unsubscribe(id) }
        return checkNotNull(children) { "No answer for $id" }
    }

    /** Twenty seconds of silence. */
    private fun addSong(title: String) = context.contentResolver.run {
        val rate = 8000
        val size = 20 * rate * 2
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            .put("RIFF".toByteArray()).putInt(36 + size).put("WAVEfmt ".toByteArray()).putInt(16)
            .putShort(1).putShort(1).putInt(rate).putInt(rate * 2).putShort(2).putShort(16)
            .put("data".toByteArray()).putInt(size)
        val values = ContentValues().apply {
            put(MediaStore.Audio.Media.DISPLAY_NAME, "$title.wav")
            put(MediaStore.Audio.Media.MIME_TYPE, "audio/x-wav")
            put(MediaStore.Audio.Media.RELATIVE_PATH, "Music")
            put(MediaStore.Audio.Media.IS_PENDING, 1)
        }
        val uri = checkNotNull(insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values))
        checkNotNull(openOutputStream(uri)).use { it.write(header.array() + ByteArray(size)) }
        update(uri, ContentValues().apply { put(MediaStore.Audio.Media.IS_PENDING, 0) }, null, null)
        uri
    }
}

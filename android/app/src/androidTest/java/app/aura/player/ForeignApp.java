package app.aura.player;

import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.media.browse.MediaBrowser;
import android.net.Uri;

import java.io.IOException;

/**
 * Tries to get into the library as any app on the device could. It belongs to the package of the tests, so it runs in
 * a process and under a user of its own, where nothing of AURA is available, not even Kotlin.
 */
public final class ForeignApp extends BroadcastReceiver {
    static final int LET_IN = 1;
    static final int REFUSED = 2;

    @Override
    public void onReceive(Context context, Intent intent) {
        // An answer other than a refusal would already say whether there is a file.
        try {
            context.getContentResolver().openInputStream(Uri.parse("content://app.aura.player.covers/1")).close();
            setResultCode(LET_IN);
            return;
        } catch (IOException exception) {
            setResultCode(LET_IN);
            return;
        } catch (SecurityException expected) {
            // Now for the library itself.
        }
        final PendingResult result = goAsync();
        new MediaBrowser(
                context.getApplicationContext(),
                new ComponentName("app.aura.player", "app.aura.player.CarLibrary"),
                new MediaBrowser.ConnectionCallback() {
                    @Override
                    public void onConnected() {
                        result.setResultCode(LET_IN);
                        result.finish();
                    }

                    @Override
                    public void onConnectionFailed() {
                        result.setResultCode(REFUSED);
                        result.finish();
                    }
                },
                null).connect();
    }
}

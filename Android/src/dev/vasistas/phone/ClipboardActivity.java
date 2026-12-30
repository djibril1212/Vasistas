package dev.vasistas.phone;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import java.util.concurrent.SynchronousQueue;
import java.util.concurrent.TimeUnit;

/** Comes to the front without drawing anything, reads the clipboard and leaves. */
public final class ClipboardActivity extends Activity {
    private static final SynchronousQueue<String> TEXT = new SynchronousQueue<>();

    static String read(Context context) throws Exception {
        context.startActivity(new Intent(context, ClipboardActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_ANIMATION));
        String text = TEXT.poll(4, TimeUnit.SECONDS);
        if (text == null) throw new Problem("Android didn't give the clipboard. Unlock the phone and try again.");
        return text;
    }

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (!focused || isFinishing()) return;
        ClipData clip = getSystemService(ClipboardManager.class).getPrimaryClip();
        CharSequence text = clip == null || clip.getItemCount() == 0 ? "" : clip.getItemAt(0).coerceToText(this);
        // Dropped if nobody waits any more.
        TEXT.offer(text == null ? "" : text.toString());
        finish();
        overridePendingTransition(0, 0);
    }
}

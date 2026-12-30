package dev.vasistas.phone;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.SystemClock;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

/** The key of the current session, in memory only, and the switch the person holds. */
final class Session {
    private static final long IDLE = 30 * 60 * 1000;
    private static String token;
    private static long lastCommand;

    static synchronized void begin(String key) {
        token = key;
        lastCommand = SystemClock.elapsedRealtime();
    }

    static synchronized void end() { token = null; }

    static synchronized boolean active() {
        if (token != null && SystemClock.elapsedRealtime() - lastCommand > IDLE) token = null;
        return token != null;
    }

    static synchronized boolean accepts(String key) {
        return active() && MessageDigest.isEqual(token.getBytes(StandardCharsets.UTF_8), key.getBytes(StandardCharsets.UTF_8));
    }

    static synchronized void touch() { lastCommand = SystemClock.elapsedRealtime(); }

    private static SharedPreferences settings(Context context) {
        return context.getSharedPreferences("access", Context.MODE_PRIVATE);
    }

    /** Set with the button on the phone. It survives restarts and nothing on the computer can undo it. */
    static boolean blocked(Context context) { return settings(context).getBoolean("blocked", false); }

    static void setBlocked(Context context, boolean blocked) {
        settings(context).edit().putBoolean("blocked", blocked).commit();
    }

    private Session() {}
}

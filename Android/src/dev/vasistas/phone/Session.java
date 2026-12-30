package dev.vasistas.phone;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.SystemClock;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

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

    /** For the Wi-Fi, where the key itself comes through an encrypted channel. */
    static synchronized boolean holds(String key) { return active() && token.equals(key); }

    static synchronized boolean active() {
        if (token != null && SystemClock.elapsedRealtime() - lastCommand > IDLE) token = null;
        return token != null;
    }

    /** Shows knowledge of the key without saying it. Null once the session is over. */
    static synchronized String prove(String what) throws GeneralSecurityException {
        if (!active()) return null;
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(token.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
        StringBuilder hex = new StringBuilder();
        for (byte b : mac.doFinal(what.getBytes(StandardCharsets.UTF_8))) hex.append(String.format("%02x", b));
        return hex.toString();
    }

    static boolean accepts(String proof, String what) throws GeneralSecurityException {
        String expected = prove(what);
        return expected != null && MessageDigest.isEqual(expected.getBytes(StandardCharsets.UTF_8), proof.getBytes(StandardCharsets.UTF_8));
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

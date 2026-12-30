package dev.vasistas.phone;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.SystemClock;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.util.Locale;
import java.util.concurrent.CompletableFuture;

/** The one computer allowed in over Wi-Fi, and the short moment in which the person lets it in. */
final class Pairing {
    private static final long WINDOW = 2 * 60 * 1000;
    private static final int ATTEMPTS = 3;

    // All of this is about the moment only: it goes with the app's process.
    private static long until;
    private static int attempts;
    private static String computer, code;
    private static CompletableFuture<Boolean> answer;

    /** Opened from the phone's own screen, never from a computer. */
    static synchronized void begin() {
        cancel();
        // Whoever controls the phone must not be able to say yes in the person's place.
        Session.end();
        until = SystemClock.elapsedRealtime() + WINDOW;
        attempts = 0;
    }

    /** Also takes back a yes that the computer hasn't followed up yet. */
    static synchronized void cancel() {
        settle(false);
        answer = null;
        until = 0;
    }

    static synchronized boolean open() { return SystemClock.elapsedRealtime() < until; }

    /** The computer that asks and the digits to compare, or null while nobody does. */
    static synchronized String[] question() { return open() && answer != null && !answer.isDone() ? new String[] {computer, code} : null; }

    static synchronized void settle(boolean same) { if (answer != null) answer.complete(same); }

    /** Counts an attempt. False once there were too many, or outside of the moment. */
    static synchronized boolean attempt() { return open() && answer == null && ++attempts <= ATTEMPTS; }

    /** Shows the question. Null if another computer already asks. */
    static synchronized CompletableFuture<Boolean> ask(String name, String digits) {
        if (!open() || answer != null) return null;
        computer = name;
        code = digits;
        return answer = new CompletableFuture<>();
    }

    static synchronized void drop(CompletableFuture<Boolean> question) { if (answer == question) answer = null; }

    /** Lets the computer in, unless the person has cancelled or the moment has passed since. */
    static synchronized boolean admit(Context context, CompletableFuture<Boolean> question, String name, String key)
            throws GeneralSecurityException {
        if (!open() || answer != question) return false;
        settings(context).edit().putString("computer", name).putString("key", hash(key)).commit();
        until = 0;
        return true;
    }

    // MARK: What stays

    private static SharedPreferences settings(Context context) {
        return context.getSharedPreferences("wifi", Context.MODE_PRIVATE);
    }

    /** The name of the computer that may come in over Wi-Fi, or null. */
    static String computer(Context context) { return settings(context).getString("computer", null); }

    static void forget(Context context) {
        settings(context).edit().clear().commit();
        Session.end();
    }

    static boolean knows(Context context, String key) throws GeneralSecurityException {
        String expected = settings(context).getString("key", null);
        return expected != null && !key.isEmpty()
                && MessageDigest.isEqual(expected.getBytes(StandardCharsets.UTF_8), hash(key).getBytes(StandardCharsets.UTF_8));
    }

    static byte[] digest(String what) throws GeneralSecurityException {
        return MessageDigest.getInstance("SHA-256").digest(what.getBytes(StandardCharsets.UTF_8));
    }

    static String hash(String what) throws GeneralSecurityException { return hex(digest(what)); }

    static String hex(byte[] bytes) {
        StringBuilder hex = new StringBuilder();
        for (byte b : bytes) hex.append(String.format("%02x", b));
        return hex.toString();
    }

    /** Six digits that both ends work out from what they really exchanged. Someone in between would
     *  have exchanged something else with each of them, and can't choose it to make the digits agree. */
    static String digits(String certificate, String key, String nonce) throws GeneralSecurityException {
        byte[] hash = digest("vasistas-pair:" + certificate + ":" + key + ":" + nonce);
        long number = 0;
        for (int i = 0; i < 6; i++) number = number << 8 | (hash[i] & 0xff);
        return String.format(Locale.ROOT, "%06d", number % 1_000_000);
    }

    private Pairing() {}
}

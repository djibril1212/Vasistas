package dev.vasistas.phone;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.Process;

/** Receives the key of a new session from adb, and from nobody else: Android vouches for the caller. */
public final class SessionProvider extends ContentProvider {
    @Override public Bundle call(String method, String argument, Bundle extras) {
        int caller = Binder.getCallingUid();
        if (caller != Process.SHELL_UID && caller != Process.ROOT_UID) throw new SecurityException("Only adb may do this.");
        String token = extras == null ? null : extras.getString("token");
        Bundle answer = new Bundle();
        if ("end".equals(method)) {
            Session.end();
            answer.putString("answer", "VASISTAS_ENDED");
        } else if (!"begin".equals(method) || token == null || token.length() < 32) {
            answer.putString("answer", "VASISTAS_NO_TOKEN");
        } else if (!PhoneService.running()) {
            answer.putString("answer", "VASISTAS_SERVICE_OFF");
        } else if (Pairing.open()) {
            // An agent could otherwise answer in the person's place.
            answer.putString("answer", "VASISTAS_PAIRING");
        } else {
            Session.begin(token);
            answer.putString("answer", "VASISTAS_READY");
        }
        return answer;
    }

    // There is no data here, only the call above.
    @Override public boolean onCreate() { return true; }
    @Override public Cursor query(Uri uri, String[] columns, String where, String[] values, String order) { return null; }
    @Override public String getType(Uri uri) { return null; }
    @Override public Uri insert(Uri uri, ContentValues values) { return null; }
    @Override public int delete(Uri uri, String where, String[] values) { return 0; }
    @Override public int update(Uri uri, ContentValues content, String where, String[] values) { return 0; }
}

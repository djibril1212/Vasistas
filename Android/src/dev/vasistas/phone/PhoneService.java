package dev.vasistas.phone;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.app.KeyguardManager;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ResolveInfo;
import android.graphics.Bitmap;
import android.graphics.Path;
import android.graphics.Rect;
import android.media.AudioManager;
import android.net.Uri;
import android.os.Bundle;
import android.util.Log;
import android.view.Display;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import org.json.JSONArray;
import org.json.JSONObject;

/** Applies the computer's commands to whatever is on screen. Android starts it once the person allows it. */
public final class PhoneService extends AccessibilityService {
    private static volatile PhoneService current;
    private Server server;
    private Wifi wifi;

    static boolean running() { return current != null && current.server != null; }

    @Override protected void onServiceConnected() {
        try {
            server = new Server(this::handle);
            current = this;
        } catch (IOException taken) {
            disableSelf();
            return;
        }
        matchWifi(this);
    }

    /** Listens on the Wi-Fi only for a computer that was paired, or while one is being paired. */
    static void matchWifi(Context context) {
        PhoneService service = current;
        if (service == null) return;
        boolean wanted = Pairing.open() || Pairing.computer(context) != null;
        if (wanted == (service.wifi != null)) return;
        if (wanted) {
            try { service.wifi = new Wifi(service, service::handle); }
            catch (IOException | GeneralSecurityException unavailable) { Log.w("Vasistas", "No Wi-Fi", unavailable); }
        } else {
            service.wifi.close();
            service.wifi = null;
        }
    }

    @Override public boolean onUnbind(Intent intent) {
        current = null;
        Session.end();
        if (server != null) server.close();
        server = null;
        if (wifi != null) wifi.close();
        wifi = null;
        return false;
    }

    @Override public void onAccessibilityEvent(AccessibilityEvent event) {}
    @Override public void onInterrupt() {}

    private float density() { return getResources().getDisplayMetrics().density; }

    private Rect bounds() { return getSystemService(WindowManager.class).getMaximumWindowMetrics().getBounds(); }

    private Server.Reply handle(JSONObject request) throws Exception {
        String command = request.optString("cmd");
        Server.Reply reply = new Server.Reply();
        if (command.equals("stop")) { Session.end(); return reply; }
        // Blocked from the phone: nothing is seen or touched until it is allowed there.
        if (Session.blocked(this) && !command.equals("ping")) throw new Problem("stopped-on-phone");
        if (command.equals("ping") || command.equals("access")) return reply;
        // Nobody gets past the lock screen from here.
        if (getSystemService(KeyguardManager.class).isDeviceLocked()) throw new Problem("Locked");

        switch (command) {
            case "screen": screen(reply); break;
            case "elements":
                reply.body = Elements.describe(getWindows(), density(), bounds()).toString().getBytes(StandardCharsets.UTF_8);
                break;
            case "tap": {
                Path path = at(request, "x", "y");
                long hold = Math.max(60, (long) (request.optDouble("hold", 0) * 1000));
                GestureDescription.Builder gesture = new GestureDescription.Builder()
                        .addStroke(new GestureDescription.StrokeDescription(path, 0, Math.min(hold, 30_000)));
                if (request.optInt("count", 1) == 2) {
                    gesture.addStroke(new GestureDescription.StrokeDescription(path, 160, 60));
                }
                perform(gesture.build());
                break;
            }
            case "swipe": swipe(request); break;
            case "pinch": pinch(request); break;
            case "type": type(request); break;
            case "back": global(GLOBAL_ACTION_BACK); break;
            case "home": global(GLOBAL_ACTION_HOME); break;
            case "gesture":
                switch (request.optString("name")) {
                    case "app_switcher": global(GLOBAL_ACTION_RECENTS); break;
                    case "notifications": global(GLOBAL_ACTION_NOTIFICATIONS); break;
                    case "control_center": global(GLOBAL_ACTION_QUICK_SETTINGS); break;
                    case "spotlight": search(); break;
                    default: throw new Problem("Android has no such gesture.");
                }
                break;
            case "press": press(request.optString("button")); break;
            case "open": {
                Intent intent = getPackageManager().getLaunchIntentForPackage(request.optString("bundle"));
                if (intent == null) throw new Problem("No such app on this phone.");
                bring(intent);
                break;
            }
            case "url": {
                Uri link = Uri.parse(request.optString("url"));
                if (link.getScheme() == null) throw new Problem("That isn't a link.");
                bring(new Intent(Intent.ACTION_VIEW, link));
                break;
            }
            case "apps": {
                JSONArray apps = new JSONArray();
                Intent launchable = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
                for (ResolveInfo app : getPackageManager().queryIntentActivities(launchable, 0)) {
                    apps.put(new JSONObject().put("name", app.loadLabel(getPackageManager()).toString())
                            .put("bundle", app.activityInfo.packageName));
                }
                reply.body = apps.toString().getBytes(StandardCharsets.UTF_8);
                break;
            }
            case "clipboard":
                if (request.has("text")) {
                    getSystemService(ClipboardManager.class)
                            .setPrimaryClip(ClipData.newPlainText("Vasistas", request.getString("text")));
                } else {
                    reply.body = ClipboardActivity.read(this).getBytes(StandardCharsets.UTF_8);
                }
                break;
            case "close": case "rotate": case "siri":
                throw new Problem("Vasistas can't do that on Android yet.");
            default: throw new Problem("Unknown command.");
        }
        // Blocked while it was being read: keep it on the phone.
        if (Session.blocked(this)) throw new Problem("stopped-on-phone");
        return reply;
    }

    // MARK: Seeing

    private void screen(Server.Reply reply) throws Exception {
        for (int attempt = 0; ; attempt++) {
            CompletableFuture<Object> result = new CompletableFuture<>();
            takeScreenshot(Display.DEFAULT_DISPLAY, Runnable::run, new TakeScreenshotCallback() {
                @Override public void onSuccess(ScreenshotResult shot) { result.complete(shot); }
                @Override public void onFailure(int code) { result.complete(code); }
            });
            Object answer = await(result, 10);
            if (answer instanceof ScreenshotResult) {
                ScreenshotResult shot = (ScreenshotResult) answer;
                Bitmap picture = Bitmap.wrapHardwareBuffer(shot.getHardwareBuffer(), shot.getColorSpace());
                shot.getHardwareBuffer().close();
                if (picture == null) break;
                ByteArrayOutputStream jpeg = new ByteArrayOutputStream();
                picture.copy(Bitmap.Config.ARGB_8888, false).compress(Bitmap.CompressFormat.JPEG, 80, jpeg);
                reply.header.put("width", Math.round(picture.getWidth() / density()));
                reply.header.put("height", Math.round(picture.getHeight() / density()));
                reply.body = jpeg.toByteArray();
                return;
            }
            // Android allows about one or three pictures a second, depending on its version.
            if ((Integer) answer != ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT || attempt == 12) break;
            Thread.sleep(100);
        }
        throw new Problem("Couldn't capture the screen.");
    }

    // MARK: Touching

    /** A point of the request, given in the units of the picture, as a path to put a finger on. */
    private Path at(JSONObject request, String x, String y) throws Problem {
        Path path = new Path();
        float[] point = point(request, x, y);
        path.moveTo(point[0], point[1]);
        return path;
    }

    private float[] point(JSONObject request, String x, String y) throws Problem {
        Rect bounds = bounds();
        double px = request.optDouble(x, -1) * density();
        double py = request.optDouble(y, -1) * density();
        if (!(px >= 0 && py >= 0 && px < bounds.width() && py < bounds.height())) {
            throw new Problem("The point is outside the current screen. Check the screen and try again.");
        }
        return new float[] {(float) px, (float) py};
    }

    private void swipe(JSONObject request) throws Exception {
        float[] start = point(request, "x1", "y1");
        float[] end = point(request, "x2", "y2");
        long hold = millis(request, "hold", 0);
        long move = millis(request, "duration", 200);
        long linger = millis(request, "linger", 0);
        Path rest = new Path();
        rest.moveTo(start[0], start[1]);
        Path line = new Path();
        line.moveTo(start[0], start[1]);
        line.lineTo(end[0], end[1]);
        Path still = new Path();
        still.moveTo(end[0], end[1]);

        // One finger that rests, travels, then rests again: each part continues the one before.
        GestureDescription.StrokeDescription stroke = null;
        if (hold > 0) {
            stroke = new GestureDescription.StrokeDescription(rest, 0, hold, true);
            perform(new GestureDescription.Builder().addStroke(stroke).build());
        }
        stroke = stroke == null ? new GestureDescription.StrokeDescription(line, 0, move, linger > 0)
                : stroke.continueStroke(line, 0, move, linger > 0);
        perform(new GestureDescription.Builder().addStroke(stroke).build());
        if (linger > 0) {
            perform(new GestureDescription.Builder().addStroke(stroke.continueStroke(still, 0, linger, false)).build());
        }
    }

    private static long millis(JSONObject request, String key, long otherwise) {
        double seconds = request.optDouble(key, 0);
        return seconds > 0 ? Math.min((long) Math.ceil(seconds * 1000), 30_000) : otherwise;
    }

    private void pinch(JSONObject request) throws Exception {
        float[] center = point(request, "x", "y");
        float from = (float) request.optDouble("from", 0) * density() / 2;
        float to = (float) request.optDouble("to", 0) * density() / 2;
        GestureDescription.Builder gesture = new GestureDescription.Builder();
        Rect bounds = bounds();
        for (int side = -1; side <= 1; side += 2) {
            Path path = new Path();
            path.moveTo(clamp(center[0] + side * from, bounds.width()), center[1]);
            path.lineTo(clamp(center[0] + side * to, bounds.width()), center[1]);
            gesture.addStroke(new GestureDescription.StrokeDescription(path, 0, 400));
        }
        perform(gesture.build());
    }

    /** Most home screens keep their search above the apps, a swipe up away. */
    private void search() throws Exception {
        global(GLOBAL_ACTION_HOME);
        Thread.sleep(800);
        // The person may have stopped access in between.
        if (Session.blocked(this)) throw new Problem("stopped-on-phone");
        Rect bounds = bounds();
        Path up = new Path();
        up.moveTo(bounds.width() / 2f, bounds.height() * 0.7f);
        up.lineTo(bounds.width() / 2f, bounds.height() * 0.25f);
        perform(new GestureDescription.Builder().addStroke(new GestureDescription.StrokeDescription(up, 0, 250)).build());
        for (int look = 0; look < 10; look++) {
            Thread.sleep(200);
            if (Session.blocked(this)) throw new Problem("stopped-on-phone");
            AccessibilityNodeInfo field = editable(getRootInActiveWindow());
            if (field != null && field.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return;
        }
        throw new Problem("Search didn't open. Look at the screen before retrying.");
    }

    private static AccessibilityNodeInfo editable(AccessibilityNodeInfo node) {
        if (node == null || !node.isVisibleToUser()) return null;
        if (node.isEditable()) return node;
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo found = editable(node.getChild(i));
            if (found != null) return found;
        }
        return null;
    }

    private static float clamp(float value, int limit) { return Math.max(1, Math.min(value, limit - 2)); }

    private void perform(GestureDescription gesture) throws Exception {
        CompletableFuture<Boolean> done = new CompletableFuture<>();
        boolean sent = dispatchGesture(gesture, new GestureResultCallback() {
            @Override public void onCompleted(GestureDescription description) { done.complete(true); }
            @Override public void onCancelled(GestureDescription description) { done.complete(false); }
        }, null);
        if (!sent || !await(done, 40)) throw new Problem("The touch was interrupted. Look at the screen before retrying.");
    }

    private static <T> T await(CompletableFuture<T> future, int seconds) throws Problem, InterruptedException, ExecutionException {
        try { return future.get(seconds, TimeUnit.SECONDS); }
        catch (TimeoutException late) { throw new Problem("Android didn't answer in time. Look at the screen before retrying."); }
    }

    /** Opens an app and waits for it: just after Home, Android holds new apps back for a few seconds. */
    private void bring(Intent intent) throws Exception {
        ResolveInfo app = getPackageManager().resolveActivity(intent, 0);
        try { startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); }
        catch (android.content.ActivityNotFoundException none) { throw new Problem("No app on this phone opens that."); }
        // "android" is the question of which app to use, which comes from the system.
        String wanted = app == null ? null : app.activityInfo.packageName;
        for (int i = 0; i < 80; i++) {
            AccessibilityNodeInfo front = getRootInActiveWindow();
            if (front != null && wanted != null && wanted.contentEquals(String.valueOf(front.getPackageName()))) return;
            Thread.sleep(100);
        }
        throw new Problem("The app was asked to open but isn't in front yet. Look at the screen before retrying.");
    }

    private void global(int action) throws Problem {
        if (!performGlobalAction(action)) throw new Problem("Android refused.");
    }

    private void press(String button) throws Problem {
        int step;
        switch (button) {
            case "volume_up": step = AudioManager.ADJUST_RAISE; break;
            case "volume_down": step = AudioManager.ADJUST_LOWER; break;
            default: throw new Problem("This phone has no such button.");
        }
        getSystemService(AudioManager.class).adjustSuggestedStreamVolume(step, AudioManager.STREAM_MUSIC, AudioManager.FLAG_SHOW_UI);
    }

    // MARK: Typing

    private void type(JSONObject request) throws Exception {
        AccessibilityNodeInfo field = findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
        if (field == null || !field.isEditable()) throw new Problem("No field has the keyboard. Tap the field first.");
        int deletions = request.optInt("delete", 0);
        if (deletions < 0 || deletions > 2000) throw new Problem("Invalid delete count.");
        String typed = request.optString("text");
        // A final return means send, search or next, as on a keyboard.
        boolean enter = typed.endsWith("\n") && !field.isMultiLine();
        if (enter) typed = typed.substring(0, typed.length() - 1);

        // What a password field holds can't be read back, so it can only be replaced.
        if (field.isPassword() && !request.optBoolean("clear") && field.getText() != null && field.getText().length() > 0) {
            throw new Problem("This password field already holds something. Clear it first.");
        }
        String text = field.isPassword() || field.isShowingHintText() || field.getText() == null ? "" : field.getText().toString();
        int start = field.getTextSelectionStart();
        int end = field.getTextSelectionEnd();
        if (start < 0 || end < 0 || Math.max(start, end) > text.length()) start = end = text.length();
        String before = text.substring(0, Math.min(start, end));
        String after = text.substring(Math.max(start, end));
        if (request.optBoolean("clear")) { before = ""; after = ""; }
        // Whole characters, so that an emoji never leaves a half behind.
        int remaining = before.codePointCount(0, before.length());
        before = before.substring(0, before.offsetByCodePoints(0, Math.max(0, remaining - deletions)));

        if (!typed.isEmpty() || deletions > 0 || request.optBoolean("clear")) {
            Bundle content = new Bundle();
            content.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, before + typed + after);
            // A busy app can answer late, so a no doesn't prove that nothing was written.
            if (!field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, content)) {
                throw new Problem("The field didn't confirm the text. Look at the screen before retrying.");
            }
            Bundle caret = new Bundle();
            caret.putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, before.length() + typed.length());
            caret.putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, before.length() + typed.length());
            field.performAction(AccessibilityNodeInfo.ACTION_SET_SELECTION, caret);
        }
        if (enter && !field.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.getId())) {
            throw new Problem("The text is there, but the field has no return key.");
        }
    }
}

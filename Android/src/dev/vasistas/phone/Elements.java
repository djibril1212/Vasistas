package dev.vasistas.phone;

import android.graphics.Rect;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Names and places of what is on screen, as TalkBack would know them. */
final class Elements {
    private final JSONArray found = new JSONArray();
    private final float density;
    private final Rect screen;

    private Elements(float density, Rect screen) {
        this.density = density;
        this.screen = screen;
    }

    static JSONObject describe(List<AccessibilityWindowInfo> windows, float density, Rect screen) throws JSONException {
        Elements elements = new Elements(density, screen);
        boolean keyboard = false;
        for (AccessibilityWindowInfo window : windows) {
            // The keys of the on-screen keyboard would drown everything else.
            if (window.getType() == AccessibilityWindowInfo.TYPE_INPUT_METHOD) { keyboard = true; continue; }
            AccessibilityNodeInfo root = window.getRoot();
            if (root != null) elements.walk(root);
        }
        return new JSONObject().put("elements", elements.found).put("keyboard", keyboard);
    }

    private void walk(AccessibilityNodeInfo node) throws JSONException {
        if (!node.isVisibleToUser() || found.length() >= 500) return;
        String label = label(node);
        String value = "";
        boolean control = node.isClickable() || node.isCheckable();
        boolean editable = node.isEditable();
        boolean gathered = false;
        if (editable) {
            CharSequence hint = node.getHintText();
            if (!node.isPassword() && !node.isShowingHintText() && node.getText() != null) value = node.getText().toString();
            if (node.getContentDescription() == null) label = hint == null ? "" : hint.toString();
        } else if (control && label.isEmpty()) {
            // A row is one thing to tap, though Android names only the texts inside it.
            List<String> texts = new ArrayList<>();
            gathered = gather(node, texts);
            if (!texts.isEmpty()) {
                label = texts.get(0);
                value = String.join(", ", texts.subList(1, texts.size()));
            }
        }
        if (node.isCheckable()) value = (value.isEmpty() ? "" : value + ", ") + (node.isChecked() ? "1" : "0");
        if (!label.isEmpty() || !value.isEmpty()) add(node, label, value);
        // The texts of a row were just said, unless it holds controls of its own.
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo child = node.getChild(i);
            if (child != null && !(gathered && !label.isEmpty() && !holdsControl(child))) walk(child);
        }
    }

    private static String label(AccessibilityNodeInfo node) {
        CharSequence text = node.getContentDescription() != null ? node.getContentDescription() : node.getText();
        return text == null ? "" : text.toString().trim();
    }

    private static boolean holdsControl(AccessibilityNodeInfo node) {
        if (node.isClickable() || node.isCheckable() || node.isEditable()) return true;
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo child = node.getChild(i);
            if (child != null && holdsControl(child)) return true;
        }
        return false;
    }

    /** Collects the texts of a control, without going into the controls it contains. */
    private static boolean gather(AccessibilityNodeInfo node, List<String> texts) {
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo child = node.getChild(i);
            if (child == null || !child.isVisibleToUser() || holdsControl(child) && (child.isClickable() || child.isEditable())) continue;
            String text = label(child);
            if (!text.isEmpty()) texts.add(text);
            gather(child, texts);
        }
        return true;
    }

    private void add(AccessibilityNodeInfo node, String label, String value) throws JSONException {
        Rect frame = new Rect();
        node.getBoundsInScreen(frame);
        // The visible part: a tap has to land on it.
        if (!frame.intersect(screen) || frame.isEmpty()) return;
        found.put(new JSONObject().put("kind", kind(node)).put("label", shorten(label)).put("value", shorten(value))
                .put("x", Math.round(frame.exactCenterX() / density)).put("y", Math.round(frame.exactCenterY() / density))
                .put("width", Math.max(1, Math.round(frame.width() / density)))
                .put("height", Math.max(1, Math.round(frame.height() / density))));
    }

    private static String kind(AccessibilityNodeInfo node) {
        String name = String.valueOf(node.getClassName());
        if (node.isPassword()) return "password";
        if (node.isEditable()) return "field";
        if (node.isCheckable()) return "switch";
        if (name.endsWith("SeekBar")) return "slider";
        if (node.isClickable()) return "button";
        if (name.endsWith("ImageView") || name.endsWith("Image")) return "image";
        return "text";
    }

    private static String shorten(String text) {
        return text.codePointCount(0, text.length()) <= 2000 ? text : text.substring(0, text.offsetByCodePoints(0, 2000));
    }
}

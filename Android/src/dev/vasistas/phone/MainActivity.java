package dev.vasistas.phone;

import android.app.Activity;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.widget.Button;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.net.InetAddress;
import java.util.List;
import java.util.Objects;

/** Says who can see the phone, and holds the switch. The same screen as on an iPhone. */
public final class MainActivity extends Activity {
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final GradientDrawable shape = new GradientDrawable();
    private TextView title, detail;
    private Button action, second;
    // The code on screen, and since when: a yes only counts for what the person has had time to read.
    private String shown;
    private long shownAt;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (getActionBar() != null) getActionBar().hide();
        int side = dp(24);

        ImageView icon = new ImageView(this);
        icon.setImageResource(R.mipmap.icon);
        icon.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        title = text(android.R.attr.textColorPrimary, 30);
        title.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        title.setAccessibilityHeading(true);
        detail = text(android.R.attr.textColorSecondary, 17);
        detail.setLineSpacing(0, 1.2f);
        // What just happened is also said aloud.
        title.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);

        LinearLayout words = new LinearLayout(this);
        words.setOrientation(LinearLayout.VERTICAL);
        words.setGravity(Gravity.CENTER);
        words.addView(icon, new LinearLayout.LayoutParams(dp(88), dp(88)));
        words.addView(title, spaced(32));
        words.addView(detail, spaced(12));
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.addView(words);

        action = new Button(this);
        action.setAllCaps(false);
        action.setTextColor(0xFFFFFFFF);
        shape.setCornerRadius(dp(28));
        action.setBackground(new RippleDrawable(ColorStateList.valueOf(0x40FFFFFF), shape, null));
        action.setStateListAnimator(null);
        action.setTextSize(17);
        action.setOnClickListener(button -> act());
        // Nothing drawn over the screen may borrow the finger.
        action.setFilterTouchesWhenObscured(true);

        second = new Button(this, null, android.R.attr.borderlessButtonStyle);
        second.setAllCaps(false);
        second.setTextSize(17);
        second.setFilterTouchesWhenObscured(true);
        second.setOnClickListener(button -> actOnWifi());

        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.addView(scroll, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1));
        page.addView(action, spaced(16));
        LinearLayout.LayoutParams bottom = spaced(4);
        bottom.bottomMargin = dp(8);
        page.addView(second, bottom);
        second.setMinHeight(dp(48));
        action.setMinHeight(dp(56));
        page.setOnApplyWindowInsetsListener((view, insets) -> {
            android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            view.setPadding(side + bars.left, side + bars.top, side + bars.right, side + bars.bottom);
            return WindowInsets.CONSUMED;
        });
        getWindow().setDecorFitsSystemWindows(false);
        getWindow().setNavigationBarColor(0);
        setContentView(page);
    }

    private TextView text(int color, int size) {
        TextView view = new TextView(this);
        view.setTextSize(size);
        view.setGravity(Gravity.CENTER);
        android.content.res.TypedArray theme = obtainStyledAttributes(new int[] {color});
        view.setTextColor(theme.getColorStateList(0));
        theme.recycle();
        return view;
    }

    private LinearLayout.LayoutParams spaced(int top) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        params.topMargin = dp(top);
        return params;
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }

    private void act() {
        String[] question = Pairing.question();
        if (question != null || shown != null) {
            // This button said Cancel an instant ago.
            if (question != null && question[1].equals(shown) && SystemClock.elapsedRealtime() - shownAt > 1000) Pairing.settle(true);
        } else if (Pairing.open()) Pairing.cancel();
        else if (Session.blocked(this)) Session.setBlocked(this, false);
        else if (PhoneService.running()) Session.setBlocked(this, true);
        // In a task of its own: opening Vasistas again must show this screen, not the settings.
        else startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        refresh();
    }

    private void actOnWifi() {
        // The same goes for No, which must not become Forget or a new pairing.
        if (Pairing.question() != null || shown != null) Pairing.cancel();
        else if (Pairing.computer(this) != null) Pairing.forget(this);
        else Pairing.begin();
        refresh();
    }

    private void refresh() {
        PhoneService.matchWifi(this);
        boolean blocked = Session.blocked(this);
        boolean allowed = PhoneService.running();
        boolean online = allowed && Session.active();
        String[] question = Pairing.question();
        String computer = Pairing.computer(this);
        boolean urgent = false;
        String code = question == null ? null : question[1];
        if (!Objects.equals(code, shown)) {
            shown = code;
            shownAt = SystemClock.elapsedRealtime();
        }
        if (question != null) {
            show(title, question[1].substring(0, 3) + " " + question[1].substring(3));
            show(detail, getString(R.string.compare_detail, question[0]));
            show(action, getString(R.string.same));
            show(second, getString(R.string.different));
        } else if (Pairing.open()) {
            List<InetAddress> addresses = Wifi.addresses(this);
            show(title, getString(R.string.pairing_title));
            show(detail, addresses.isEmpty() ? getString(R.string.pairing_offline)
                    : getString(R.string.pairing_detail, addresses.get(0).getHostAddress()));
            show(action, getString(R.string.cancel));
        } else {
            show(title, getString(blocked ? R.string.blocked_title : !allowed ? R.string.off_title : online ? R.string.online_title : R.string.offline_title));
            show(detail, getString(blocked ? R.string.blocked_detail : !allowed ? R.string.off_detail : online ? R.string.online_detail : R.string.offline_detail));
            show(action, getString(blocked ? R.string.allow : allowed ? R.string.stop : R.string.off_action));
            show(second, computer == null ? getString(R.string.pair) : getString(R.string.forget, computer));
            // Red only while there is something to cut off.
            urgent = online && !blocked;
        }
        boolean offered = question != null || (!Pairing.open() && (computer != null || (allowed && !blocked)));
        second.setVisibility(offered ? View.VISIBLE : View.INVISIBLE);
        shape.setColor(urgent ? 0xFFC62828 : accent());
        second.setTextColor(title.getTextColors());
    }

    /** The colour the person's wallpaper gave the phone, where Android offers it. */
    private int accent() {
        return Build.VERSION.SDK_INT >= 31 ? getColor(android.R.color.system_accent1_600) : 0xFF2E62D9;
    }

    // Only when it changes, or TalkBack would repeat it every second.
    private void show(TextView view, String words) {
        if (!words.contentEquals(view.getText())) view.setText(words);
    }

    private final Runnable tick = new Runnable() {
        @Override public void run() { refresh(); handler.postDelayed(this, 1000); }
    };

    @Override protected void onResume() { super.onResume(); tick.run(); }
    @Override protected void onPause() { super.onPause(); handler.removeCallbacks(tick); }

    /** Pairing only lasts while the person looks at it. */
    @Override protected void onStop() {
        super.onStop();
        if (isChangingConfigurations() || !Pairing.open()) return;
        Pairing.cancel();
        PhoneService.matchWifi(this);
    }
}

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

/** Says who can see the phone, and holds the switch. The same screen as on an iPhone. */
public final class MainActivity extends Activity {
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final GradientDrawable shape = new GradientDrawable();
    private TextView title, detail;
    private Button action;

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

        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.addView(scroll, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1));
        LinearLayout.LayoutParams bottom = spaced(16);
        bottom.bottomMargin = dp(16);
        page.addView(action, bottom);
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
        if (Session.blocked(this)) Session.setBlocked(this, false);
        else if (PhoneService.running()) Session.setBlocked(this, true);
        // In a task of its own: opening Vasistas again must show this screen, not the settings.
        else startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        refresh();
    }

    private void refresh() {
        boolean blocked = Session.blocked(this);
        boolean allowed = PhoneService.running();
        boolean online = allowed && Session.active();
        show(title, blocked ? R.string.blocked_title : !allowed ? R.string.off_title : online ? R.string.online_title : R.string.offline_title);
        show(detail, blocked ? R.string.blocked_detail : !allowed ? R.string.off_detail : online ? R.string.online_detail : R.string.offline_detail);
        show(action, blocked ? R.string.allow : allowed ? R.string.stop : R.string.off_action);
        // Red only while there is something to cut off.
        boolean urgent = online && !blocked;
        shape.setColor(urgent ? 0xFFC62828 : accent());
    }

    /** The colour the person's wallpaper gave the phone, where Android offers it. */
    private int accent() {
        return Build.VERSION.SDK_INT >= 31 ? getColor(android.R.color.system_accent1_600) : 0xFF2E62D9;
    }

    // Only when it changes, or TalkBack would repeat it every second.
    private void show(TextView view, int words) {
        if (!getString(words).contentEquals(view.getText())) view.setText(words);
    }

    private final Runnable tick = new Runnable() {
        @Override public void run() { refresh(); handler.postDelayed(this, 1000); }
    };

    @Override protected void onResume() { super.onResume(); tick.run(); }
    @Override protected void onPause() { super.onPause(); handler.removeCallbacks(tick); }
}

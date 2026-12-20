package app.pairzee.pairzee;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Lock-screen-only call controls; no conversations or personal details. */
public final class IncomingCallActivity extends Activity {
    private final Handler handler = new Handler(Looper.getMainLooper());
    private String id;
    private String nonce;
    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (!active()) finish();
            else handler.postDelayed(this, 250);
        }
    };

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        windowForCall();
        showCall(getIntent());
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        showCall(intent);
    }

    private void windowForCall() {
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true);
            setTurnScreenOn(true);
        } else {
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED |
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON);
        }
    }

    private void showCall(Intent intent) {
        id = intent.getStringExtra("callId");
        nonce = intent.getStringExtra("nonce");
        if (!active()) { finish(); return; }
        LinearLayout container = new LinearLayout(this);
        container.setOrientation(LinearLayout.VERTICAL);
        container.setGravity(Gravity.CENTER);
        container.setPadding(dp(32), dp(48), dp(32), dp(48));
        container.setBackgroundColor(Color.rgb(27, 17, 33));
        TextView brand = new TextView(this);
        brand.setText("Pairzee");
        brand.setTextSize(19);
        brand.setTextColor(Color.rgb(223, 212, 255));
        brand.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        brand.setGravity(Gravity.CENTER);
        container.addView(brand);
        TextView label = new TextView(this);
        label.setText(intent.getBooleanExtra("video", false) ? "Incoming video call" : "Incoming voice call");
        label.setTextSize(27);
        label.setTextColor(Color.WHITE);
        label.setGravity(Gravity.CENTER);
        label.setPadding(0, dp(20), 0, dp(32));
        container.addView(label);
        IncomingCallSwipeView slider = new IncomingCallSwipeView(this,
            () -> performCallAction("decline"), () -> performCallAction("answer"));
        container.addView(slider, new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, dp(62)));
        setContentView(container);
        handler.removeCallbacks(tick);
        handler.post(tick);
    }

    private void performCallAction(String verb) {
        if (active()) {
            Intent launch = PairzeeNativeCallsPlugin.launchAction(this, id, nonce, verb);
            if (launch != null) startActivity(launch);
        }
        finish();
    }

    private boolean active() {
        SharedPreferences p = PairzeeNativeCallsPlugin.ringPrefs(this);
        return id != null && nonce != null
            && id.equals(p.getString(PairzeeNativeCallsPlugin.LIVE, null))
            && nonce.equals(p.getString(PairzeeNativeCallsPlugin.NONCE, null))
            && p.getLong(PairzeeNativeCallsPlugin.EXPIRES, 0L) > System.currentTimeMillis();
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    @Override protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        super.onDestroy();
    }
}

package app.pairzee.pairzee;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Gesture control for the private lock-screen activity, not the system notification. */
final class IncomingCallSwipeView extends FrameLayout {
    private static final int IDLE = 0xff29233a;
    private static final int ACCEPT = 0xff166148;
    private static final int DECLINE = 0xff932e4b;
    private static final int THUMB = 0xffdfd4ff;
    private static final int INK = 0xff1d1530;
    private static final float COMMIT = .82f;
    private final int declineId = View.generateViewId();
    private final int acceptId = View.generateViewId();
    private final TextView left, right, committingLabel;
    private final ImageView thumb;
    private final GradientDrawable track = new GradientDrawable();
    private final Runnable decline, accept;
    private final int thumbSize, inset, slop;
    private float progress, downX, downY;
    private boolean tracking, horizontal, committed;
    private ValueAnimator settle;

    IncomingCallSwipeView(Context context, Runnable decline, Runnable accept) {
        super(context);
        this.decline = decline;
        this.accept = accept;
        thumbSize = dp(48);
        inset = dp(6);
        slop = ViewConfiguration.get(context).getScaledTouchSlop();
        setLayoutDirection(LAYOUT_DIRECTION_LTR);
        setFocusable(true);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
        setContentDescription("Incoming call actions. Swipe left to decline or right to accept.");
        track.setCornerRadius(dp(40));
        setBackground(track);

        left = label("‹  Decline");
        right = label("Accept  ›");
        committingLabel = label("");
        LinearLayout labels = new LinearLayout(context);
        labels.setOrientation(LinearLayout.HORIZONTAL);
        labels.addView(left, new LinearLayout.LayoutParams(0, LayoutParams.MATCH_PARENT, 1));
        labels.addView(new View(context), new LinearLayout.LayoutParams(thumbSize, 1));
        labels.addView(right, new LinearLayout.LayoutParams(0, LayoutParams.MATCH_PARENT, 1));
        addView(labels, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        addView(committingLabel, new LayoutParams(LayoutParams.MATCH_PARENT,
            LayoutParams.MATCH_PARENT, Gravity.CENTER));

        thumb = new ImageView(context);
        thumb.setImageResource(android.R.drawable.ic_menu_call);
        thumb.setColorFilter(INK);
        int pad = dp(12);
        thumb.setPadding(pad, pad, pad, pad);
        thumb.setScaleType(ImageView.ScaleType.FIT_CENTER);
        thumb.setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        GradientDrawable circle = new GradientDrawable();
        circle.setShape(GradientDrawable.OVAL);
        circle.setColor(THUMB);
        thumb.setBackground(circle);
        addView(thumb, new LayoutParams(thumbSize, thumbSize, Gravity.CENTER));
        render();
    }

    private TextView label(String text) {
        TextView label = new TextView(getContext());
        label.setText(text);
        label.setTextColor(Color.WHITE);
        label.setTextSize(13);
        label.setMaxLines(1);
        label.setGravity(Gravity.CENTER);
        label.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        label.setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        return label;
    }

    @Override protected void onSizeChanged(int w, int h, int oldw, int oldh) {
        super.onSizeChanged(w, h, oldw, oldh);
        render();
    }

    @Override protected void onFocusChanged(boolean gain, int direction, android.graphics.Rect previous) {
        super.onFocusChanged(gain, direction, previous);
        render();
    }

    private float travel() {
        return Math.max(1, (getWidth() - thumbSize) / 2f - inset);
    }

    private void render() {
        if (thumb == null) return;
        float strength = Math.min(1f, Math.abs(progress) * 1.45f);
        int tint = progress < 0 ? DECLINE : ACCEPT;
        track.setColor(Color.rgb(
            channel(Color.red(IDLE), Color.red(tint), strength),
            channel(Color.green(IDLE), Color.green(tint), strength),
            channel(Color.blue(IDLE), Color.blue(tint), strength)));
        track.setStroke(isFocused() ? dp(2) : 0, isFocused() ? THUMB : Color.TRANSPARENT);
        thumb.setTranslationX(progress * travel());
        boolean choosing = Math.abs(progress) >= .35f;
        left.setVisibility(choosing ? INVISIBLE : VISIBLE);
        right.setVisibility(choosing ? INVISIBLE : VISIBLE);
        committingLabel.setVisibility(choosing ? VISIBLE : INVISIBLE);
        if (choosing) {
            String selection = progress < 0 ? "Decline" : "Accept";
            if (!selection.contentEquals(committingLabel.getText())) committingLabel.setText(selection);
        }
    }

    private static int channel(int a, int b, float t) {
        return Math.round(a + (b - a) * t);
    }

    @Override public boolean onTouchEvent(MotionEvent e) {
        if (committed) return false;
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                if (Math.abs(e.getX() - (getWidth() / 2f + progress * travel())) > thumbSize / 2f)
                    return false;
                if (settle != null) settle.cancel();
                downX = e.getX() - progress * travel();
                downY = e.getY();
                horizontal = false;
                tracking = true;
                return true;
            case MotionEvent.ACTION_MOVE:
                if (!tracking) return true;
                float dx = e.getX() - downX;
                if (!horizontal && Math.abs(e.getY() - downY) > slop
                        && Math.abs(e.getY() - downY) > Math.abs(dx)) {
                    tracking = false;
                    reset();
                    return true;
                }
                horizontal = horizontal || Math.abs(dx) > slop;
                if (horizontal) {
                    progress = Math.max(-1f, Math.min(1f, dx / travel()));
                    render();
                }
                return true;
            case MotionEvent.ACTION_UP:
                if (tracking && horizontal) {
                    progress = Math.max(-1f, Math.min(1f, (e.getX() - downX) / travel()));
                }
                if (tracking && horizontal && Math.abs(progress) >= COMMIT) {
                    finishDirection(progress > 0);
                } else {
                    reset();
                }
                tracking = false;
                return true;
            case MotionEvent.ACTION_CANCEL:
            case MotionEvent.ACTION_POINTER_DOWN:
                tracking = false;
                reset();
                return true;
            default:
                return true;
        }
    }

    private void reset() {
        if (settle != null) settle.cancel();
        if (progress == 0) return;
        settle = ValueAnimator.ofFloat(progress, 0f);
        settle.setDuration(190);
        settle.addUpdateListener(a -> {
            progress = (float) a.getAnimatedValue();
            render();
        });
        settle.start();
    }

    private void finishDirection(boolean answer) {
        if (committed) return;
        if (settle != null) settle.cancel();
        committed = true;
        progress = answer ? 1 : -1;
        render();
        (answer ? accept : decline).run();
    }

    @Override public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo info) {
        super.onInitializeAccessibilityNodeInfo(info);
        if (!committed) {
            info.addAction(new AccessibilityNodeInfo.AccessibilityAction(declineId, "Decline call"));
            info.addAction(new AccessibilityNodeInfo.AccessibilityAction(acceptId, "Accept call"));
        }
    }

    @Override public boolean performAccessibilityAction(int action, Bundle args) {
        if (!committed && (action == declineId || action == acceptId)) {
            finishDirection(action == acceptId);
            return true;
        }
        return super.performAccessibilityAction(action, args);
    }

    @Override public boolean onKeyUp(int keyCode, KeyEvent event) {
        if (!committed && (keyCode == KeyEvent.KEYCODE_DPAD_LEFT || keyCode == KeyEvent.KEYCODE_DPAD_RIGHT)) {
            finishDirection(keyCode == KeyEvent.KEYCODE_DPAD_RIGHT);
            return true;
        }
        return super.onKeyUp(keyCode, event);
    }

    @Override protected void onDetachedFromWindow() {
        if (settle != null) settle.cancel();
        super.onDetachedFromWindow();
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }
}

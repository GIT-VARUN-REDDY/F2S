package app.pairzee.pairzee;

import android.media.AudioManager;
import android.media.ToneGenerator;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

/** Quiet local double-beep; does not change audio focus or route. */
final class ReconnectingTone {
    private static final long MAX_MS = 40_000;
    private static final long PAIR_INTERVAL_MS = 3_000;
    private static final long BETWEEN_BEEPS_MS = 250;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable first = this::playPair;
    private final Runnable second = this::beep;
    private final Runnable expire = this::stop;
    private ToneGenerator generator;
    private long deadline;

    void start() {
        if (generator != null) return;
        try {
            generator = new ToneGenerator(AudioManager.STREAM_VOICE_CALL, 28);
            deadline = SystemClock.uptimeMillis() + MAX_MS;
            main.postDelayed(first, 600);
            main.postDelayed(expire, MAX_MS);
        } catch (RuntimeException unavailable) {
            stop();
        }
    }

    private void playPair() {
        beep();
        if (generator == null) return;
        main.postDelayed(second, BETWEEN_BEEPS_MS);
        main.postDelayed(first, PAIR_INTERVAL_MS);
    }

    private void beep() {
        if (generator == null) return;
        if (SystemClock.uptimeMillis() >= deadline) {
            stop();
            return;
        }
        try {
            generator.startTone(ToneGenerator.TONE_PROP_BEEP, 100);
        } catch (RuntimeException unavailable) {
            stop();
        }
    }

    void stop() {
        main.removeCallbacks(first);
        main.removeCallbacks(second);
        main.removeCallbacks(expire);
        ToneGenerator old = generator;
        generator = null;
        if (old == null) return;
        try {
            old.stopTone();
        } catch (RuntimeException ignored) {
        } finally {
            try {
                old.release();
            } catch (RuntimeException ignored) {
            }
        }
    }
}

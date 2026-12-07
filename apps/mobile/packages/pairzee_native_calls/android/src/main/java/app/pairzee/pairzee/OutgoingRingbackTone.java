package app.pairzee.pairzee;

import android.media.AudioManager;
import android.media.ToneGenerator;
import android.os.Handler;
import android.os.Looper;

/** Caller-only playback; the Flutter engine sends commands on the main thread. */
final class OutgoingRingbackTone {
    private static final int MAX_RINGBACK_MS = 48_000;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable expire = this::stop;
    private ToneGenerator generator;

    void start() {
        if (generator != null) return;
        try {
            generator = new ToneGenerator(AudioManager.STREAM_VOICE_CALL, 55);
            if (generator.startTone(ToneGenerator.TONE_SUP_RINGTONE, MAX_RINGBACK_MS)) {
                main.postDelayed(expire, MAX_RINGBACK_MS);
            } else {
                stop();
            }
        } catch (RuntimeException audioUnavailable) {
            stop();
        }
    }

    void stop() {
        main.removeCallbacks(expire);
        ToneGenerator previous = generator;
        generator = null;
        if (previous == null) return;
        try {
            previous.stopTone();
        } catch (RuntimeException ignored) {
            // A disconnected audio device cannot disrupt the call lifecycle.
        } finally {
            try {
                previous.release();
            } catch (RuntimeException ignored) {
                // The handle is no longer usable.
            }
        }
    }
}

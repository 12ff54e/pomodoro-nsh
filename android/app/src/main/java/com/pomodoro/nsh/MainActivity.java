package com.pomodoro.nsh;

import android.media.AudioManager;
import android.media.ToneGenerator;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.JSONMethodCodec;
import io.flutter.plugin.common.MethodChannel;

import org.json.JSONException;
import org.json.JSONObject;

public final class MainActivity extends FlutterActivity {
    static {
        System.loadLibrary("pomodoro");
    }

    private static native String dispatch(String folder, String method, String argument, long elapsedMs);

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable tick = () -> call("state", "", null);
    private MethodChannel channel;
    private ToneGenerator speaker;
    private boolean ready;
    private boolean visible;

    @Override
    public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        channel = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "pomodoro/timer", JSONMethodCodec.INSTANCE);
        channel.setMethodCallHandler((request, result) -> {
            String argument = request.arguments instanceof String ? (String) request.arguments : "";
            call(request.method, argument, result);
        });
    }

    private void call(String method, String argument, MethodChannel.Result result) {
        try {
            String reply = dispatch(getFilesDir().getAbsolutePath(), method, argument,
                    SystemClock.elapsedRealtime());
            JSONObject response = new JSONObject(reply);
            if (response.has("error")) {
                throw new JSONException(response.getString("error"));
            }
            JSONObject data = response.getJSONObject("data");
            if (!method.equals("preview")) {
                ready = true;
                handler.removeCallbacks(tick);
                if (visible) {
                    handler.postDelayed(tick, Math.max(1, response.getLong("delayMs")));
                    if (!response.isNull("cue")) play(response.getString("cue"));
                }
            }
            if (result != null) result.success(data);
            else if (visible) channel.invokeMethod("tick", data);
        } catch (JSONException ex) {
            if (result != null) result.error("timer", ex.getMessage(), null);
            else channel.invokeMethod("error", ex.getMessage());
            if (ready && visible && result == null) handler.postDelayed(tick, 1000);
        }
    }

    private void play(String cue) {
        try {
            if (speaker == null) speaker = new ToneGenerator(AudioManager.STREAM_MUSIC, 70);
            switch (cue) {
                case "Start": speaker.startTone(ToneGenerator.TONE_PROP_BEEP, 250); break;
                case "Pause": speaker.startTone(ToneGenerator.TONE_PROP_BEEP2, 200); break;
                case "Transition": speaker.startTone(ToneGenerator.TONE_PROP_PROMPT, 350); break;
                case "Finish": speaker.startTone(ToneGenerator.TONE_PROP_ACK, 500); break;
            }
        } catch (RuntimeException ex) {
            Log.w("Pomodoro", "Could not play timer tone", ex);
        }
    }

    @Override
    protected void onPause() {
        visible = false;
        handler.removeCallbacks(tick);
        if (ready) call("suspend", "", null);
        super.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        visible = true;
        if (ready) tick.run();
    }

    @Override
    public void cleanUpFlutterEngine(FlutterEngine engine) {
        handler.removeCallbacks(tick);
        ready = false;
        channel.setMethodCallHandler(null);
        if (speaker != null) {
            speaker.release();
            speaker = null;
        }
        super.cleanUpFlutterEngine(engine);
    }
}

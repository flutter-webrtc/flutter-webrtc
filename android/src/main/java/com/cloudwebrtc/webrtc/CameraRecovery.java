package com.cloudwebrtc.webrtc;

import android.content.Context;
import android.hardware.camera2.CameraManager;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import androidx.annotation.NonNull;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Gets a local camera back after it was lost, and tells Dart its tracks are muted meanwhile.
 *
 * <p>Android takes the camera away from an app when a client with a higher priority opens a conflicting one: on
 * Samsung phones face unlock does that each time the locked screen wakes. The capturer then stops
 * (onCameraDisconnected) and, before this class, started again only when an activity resumed (reStartCamera), so an
 * app that streams from a locked phone (a foreground service with the camera type) sent no video until someone
 * unlocked it, and Dart was never told.
 *
 * <p>Now each lost camera sends {@code mediaStreamTrackMuteChanged} (muted: true) for its tracks, waits until the
 * camera is available again, starts the capturer again and, with the first frame, sends muted: false. Tries are
 * spaced out ({@link #DELAYS_MS}); after the last one it waits for the next "camera available" from Android (or the
 * activity's resume, as before).
 */
class CameraRecovery implements CameraEventsHandler.Listener {
    interface Host {
        /** The tracks fed by this camera: its own and those sharing it. */
        @NonNull
        List<String> trackIdsOf(CameraEventsHandler handler);

        /** Starts the capturer of this camera again; false when it was removed meanwhile. */
        boolean restart(CameraEventsHandler handler);
    }

    private static final String TAG = FlutterWebRTCPlugin.TAG;
    static final long[] DELAYS_MS = {500, 1000, 2000, 3000, 5000, 5000, 5000, 5000, 5000, 5000};

    private final Handler main = new Handler(Looper.getMainLooper());
    private final CameraManager cameraManager;
    private final CameraEventsHandler handler;
    private final Host host;

    private boolean lost = false;
    private boolean closed = false;
    private int tries = 0;
    private boolean tryPending = false;
    private CameraManager.AvailabilityCallback waiting;

    CameraRecovery(Context context, CameraEventsHandler handler, Host host) {
        this.cameraManager = (CameraManager) context.getSystemService(Context.CAMERA_SERVICE);
        this.handler = handler;
        this.host = host;
        handler.setListener(this);
    }

    /** The app closed the camera itself: nothing to get back. */
    void close() {
        handler.setListener(null);
        main.post(() -> {
            closed = true;
            stopWaiting();
            main.removeCallbacksAndMessages(null);
        });
    }

    @Override
    public void onCameraLost(String reason) {
        // This app opened a camera itself (a new size, the other camera): that pushed this one off, nothing to get
        // back. Checked now, on the camera thread, before the new camera can close again.
        if (!lost && handler.otherCameraActive()) {
            Log.i(TAG, "CameraRecovery: camera " + handler.getCameraName() + " replaced by this app (" + reason + ")");
            return;
        }
        main.post(() -> {
            if (closed) return;
            if (!lost) {
                lost = true;
                tries = 0;
                Log.w(TAG, "CameraRecovery: camera " + handler.getCameraName() + " lost (" + reason + ")");
                sendMuted(true, reason);
            }
            tryPending = false;
            scheduleTry();
            waitForAvailable();
        });
    }

    @Override
    public void onCameraBack() {
        main.post(() -> {
            if (closed || !lost) return;
            lost = false;
            tryPending = false;
            main.removeCallbacksAndMessages(null);
            stopWaiting();
            Log.i(TAG, "CameraRecovery: camera " + handler.getCameraName() + " back after " + tries + " tries");
            sendMuted(false, "back");
        });
    }

    private void scheduleTry() {
        if (tryPending || tries >= DELAYS_MS.length) return;
        tryPending = true;
        main.postDelayed(this::tryNow, DELAYS_MS[tries]);
    }

    private void tryNow() {
        tryPending = false;
        if (closed || !lost) return;
        tries++;
        Log.i(TAG, "CameraRecovery: starting camera " + handler.getCameraName() + " again, try " + tries);
        try {
            if (!host.restart(handler)) close();
        } catch (RuntimeException e) {
            Log.w(TAG, "CameraRecovery: start failed: " + e);
            scheduleTry();
        }
    }

    /** Android says when a camera is free again (another app closed it): a new round of tries then. */
    private void waitForAvailable() {
        String name = handler.getCameraName();
        if (waiting != null || name == null || cameraManager == null) return;
        waiting = new CameraManager.AvailabilityCallback() {
            private boolean seenUnavailable = false;

            @Override
            public void onCameraUnavailable(@NonNull String cameraId) {
                if (name.equals(cameraId)) seenUnavailable = true;
            }

            @Override
            public void onCameraAvailable(@NonNull String cameraId) {
                // The first call only reports the current state; a new round needs a real change.
                if (!name.equals(cameraId) || !seenUnavailable || closed || !lost) return;
                seenUnavailable = false;
                if (tries >= DELAYS_MS.length) tries = 0;
                scheduleTry();
            }
        };
        try {
            cameraManager.registerAvailabilityCallback(waiting, main);
        } catch (RuntimeException e) {
            Log.w(TAG, "CameraRecovery: no availability callback: " + e);
            waiting = null;
        }
    }

    private void stopWaiting() {
        if (waiting == null || cameraManager == null) return;
        cameraManager.unregisterAvailabilityCallback(waiting);
        waiting = null;
    }

    private void sendMuted(boolean muted, String reason) {
        FlutterWebRTCPlugin plugin = FlutterWebRTCPlugin.sharedSingleton;
        if (plugin == null) return;
        for (String trackId : host.trackIdsOf(handler)) {
            Map<String, Object> event = new HashMap<>();
            event.put("event", "mediaStreamTrackMuteChanged");
            event.put("trackId", trackId);
            event.put("muted", muted);
            event.put("reason", reason);
            plugin.sendEvent(event);
        }
    }
}

package com.cloudwebrtc.webrtc;

import android.util.Log;

import org.webrtc.CameraVideoCapturer;

class CameraEventsHandler implements CameraVideoCapturer.CameraEventsHandler {
    public enum CameraState {
        NEW,
        OPENING,
        OPENED,
        CLOSED,
        DISCONNECTED,
        ERROR,
        FREEZED
    }
    private final static String TAG = FlutterWebRTCPlugin.TAG;
    private CameraState state = CameraState.NEW;

    /** Told when the open camera is lost (another app took it, or it failed) and when frames come again. */
    interface Listener {
        void onCameraLost(String reason);

        void onCameraBack();
    }

    /** Another camera of this app is opening or open: a disconnect then came from this app, not another one. */
    boolean otherCameraActive() {
        return ActiveCameras.otherThan(this);
    }

    private volatile Listener listener;
    private volatile String cameraName;

    void setListener(Listener listener) {
        this.listener = listener;
    }

    /** The camera last opened by this capturer (null before it opens). */
    String getCameraName() {
        return cameraName;
    }

    public void waitForCameraOpen() {
        Log.d(TAG, "CameraEventsHandler.waitForCameraOpen");
        while (state != CameraState.OPENED && state != CameraState.ERROR) {
            try {
                Thread.sleep(1);
            } catch (InterruptedException e) {
                e.printStackTrace();
            }
        }
    }

    public void waitForCameraClosed() {
        Log.d(TAG, "CameraEventsHandler.waitForCameraClosed");
        while (state != CameraState.CLOSED && state != CameraState.ERROR) {
            try {
                Thread.sleep(1);
            } catch (InterruptedException e) {
                e.printStackTrace();
            }
        }
    }

    // Camera error handler - invoked when camera can not be opened
    // or any camera exception happens on camera thread.
    @Override
    public void onCameraError(String errorDescription) {
        Log.d(TAG, String.format("CameraEventsHandler.onCameraError: errorDescription=%s", errorDescription));
        state = CameraState.ERROR;
        ActiveCameras.gone(this);
        Listener l = listener;
        if (l != null) l.onCameraLost("error: " + errorDescription);
    }

    // Called when camera is disconnected.
    @Override
    public void onCameraDisconnected() {
        Log.d(TAG, "CameraEventsHandler.onCameraDisconnected");
        state = CameraState.DISCONNECTED;
        ActiveCameras.gone(this);
        Listener l = listener;
        if (l != null) l.onCameraLost("disconnected");
    }

    // Invoked when camera stops receiving frames
    @Override
    public void onCameraFreezed(String errorDescription) {
        Log.d(TAG, String.format("CameraEventsHandler.onCameraFreezed: errorDescription=%s", errorDescription));
        state = CameraState.FREEZED;
    }

    // Callback invoked when camera is opening.
    @Override
    public void onCameraOpening(String cameraName) {
        Log.d(TAG, String.format("CameraEventsHandler.onCameraOpening: cameraName=%s", cameraName));
        this.cameraName = cameraName;
        state = CameraState.OPENING;
        ActiveCameras.opening(this);
    }

    // Callback invoked when first camera frame is available after camera is opened.
    @Override
    public void onFirstFrameAvailable() {
        Log.d(TAG, "CameraEventsHandler.onFirstFrameAvailable");
        state = CameraState.OPENED;
        Listener l = listener;
        if (l != null) l.onCameraBack();
    }

    // Callback invoked when camera closed.
    @Override
    public void onCameraClosed() {
        Log.d(TAG, "CameraEventsHandler.onCameraClosed");
        state = CameraState.CLOSED;
        ActiveCameras.gone(this);
    }
}

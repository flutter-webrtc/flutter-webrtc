package com.cloudwebrtc.webrtc;

import java.lang.reflect.Field;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * libwebrtc (webrtc-sdk 150.7871.10) marks the microphone as started
 * ({@code WebRtcAudioRecord.nativeCalledStartRecording}) before it tries to
 * start it, and leaves the mark when Android refuses ({@code AudioRecord.start}
 * status -38, seen on a Galaxy A31 while another AudioRecord of the same app
 * was being restarted). The voice engine then asks again for the
 * next call and WebRtcAudioRecord throws "startRecording called twice without
 * stopRecording" inside native code: the whole app aborts (SIGABRT). Clearing
 * the mark after a failed start lets that next try simply try again.
 */
final class MicStartRetry {
  static final String FIELD = "nativeCalledStartRecording";

  private MicStartRetry() {}

  /** Clears the "started" mark of {@code audioRecord}; true when it was set. */
  static boolean clear(Object audioRecord) {
    if (audioRecord == null) return false;
    try {
      Field field = audioRecord.getClass().getDeclaredField(FIELD);
      field.setAccessible(true);
      return ((AtomicBoolean) field.get(audioRecord)).getAndSet(false);
    } catch (Throwable e) {
      // Another libwebrtc without the mark: nothing to clear.
      return false;
    }
  }
}

package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.Test;

public class MicStartRetryTest {
  /** Shaped like WebRtcAudioRecord: the mark left after a refused start. */
  static class Record {
    private final AtomicBoolean nativeCalledStartRecording = new AtomicBoolean(true);
  }

  @Test
  public void aFailedStartNoLongerCountsAsStarted() {
    Record record = new Record();
    assertTrue(MicStartRetry.clear(record));
    // The next start passes WebRtcAudioRecord's compareAndSet(false, true).
    assertTrue(record.nativeCalledStartRecording.compareAndSet(false, true));
  }

  @Test
  public void withoutTheMarkNothingHappens() {
    assertFalse(MicStartRetry.clear(new Object()));
    assertFalse(MicStartRetry.clear(null));
  }

  @Test
  public void libwebrtcStillHasTheMark() throws Exception {
    // A libwebrtc update that renames it makes this fail: check the fix again.
    Class<?> real = Class.forName("org.webrtc.audio.WebRtcAudioRecord", false,
        getClass().getClassLoader());
    assertEquals(AtomicBoolean.class, real.getDeclaredField(MicStartRetry.FIELD).getType());
  }
}

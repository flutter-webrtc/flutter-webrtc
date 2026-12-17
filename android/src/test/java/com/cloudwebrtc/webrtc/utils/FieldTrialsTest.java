package com.cloudwebrtc.webrtc.utils;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertThrows;

import org.junit.Test;

public class FieldTrialsTest {
  private static final String WARP = "WebRTC-IceHandshakeDtls/Enabled/";

  @Test
  public void absentOrEmptyExtraChangesNothing() {
    assertEquals(WARP, FieldTrials.append(WARP, null));
    assertEquals(WARP, FieldTrials.append(WARP, ""));
    assertEquals("", FieldTrials.append("", null));
  }

  @Test
  public void appendsExtraTrialsAndAddsTrailingSlash() {
    assertEquals(
        WARP + "WebRTC-Audio-NetEqDelayManagerConfig/quantile:0.9,use_reorder_optimizer:false/",
        FieldTrials.append(
            WARP, "WebRTC-Audio-NetEqDelayManagerConfig/quantile:0.9,use_reorder_optimizer:false"));
    assertEquals("A/1/B/2/", FieldTrials.append("", "A/1/B/2/"));
  }

  @Test
  public void skipsExactRepeats() {
    assertEquals(WARP + "B/2/", FieldTrials.append(WARP, "WebRTC-IceHandshakeDtls/Enabled/B/2/"));
    assertEquals("A/1/", FieldTrials.append("", "A/1/A/1/"));
  }

  @Test
  public void throwsWhenATrialGetsTwoValues() {
    assertThrows(
        IllegalArgumentException.class,
        () -> FieldTrials.append(WARP, "WebRTC-IceHandshakeDtls/Disabled/"));
    assertThrows(IllegalArgumentException.class, () -> FieldTrials.append("", "A/1/A/2/"));
  }

  @Test
  public void throwsOnMalformedStrings() {
    for (String bad : new String[] {"A", "A/", "A/1/B", "/1/", "A//", "A/1//2/"}) {
      assertThrows(bad, IllegalArgumentException.class, () -> FieldTrials.append(WARP, bad));
    }
  }
}

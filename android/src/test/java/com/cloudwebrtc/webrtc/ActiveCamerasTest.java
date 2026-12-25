package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class ActiveCamerasTest {
  @Test
  public void anotherAppTakingTheOnlyCameraIsNotThisApp() {
    Object camera = new Object();
    ActiveCameras.opening(camera);
    assertFalse(ActiveCameras.otherThan(camera));
    ActiveCameras.gone(camera);
  }

  @Test
  public void aNewSizeOpeningPushesTheOldOneOffWithinThisApp() {
    Object old = new Object();
    Object replacement = new Object();
    ActiveCameras.opening(old);
    ActiveCameras.opening(replacement);
    assertTrue(ActiveCameras.otherThan(old));
    ActiveCameras.gone(old);
    ActiveCameras.gone(replacement);
  }

  @Test
  public void aClosedCameraNoLongerCounts() {
    Object old = new Object();
    Object closed = new Object();
    ActiveCameras.opening(old);
    ActiveCameras.opening(closed);
    ActiveCameras.gone(closed);
    assertFalse(ActiveCameras.otherThan(old));
    ActiveCameras.gone(old);
  }
}

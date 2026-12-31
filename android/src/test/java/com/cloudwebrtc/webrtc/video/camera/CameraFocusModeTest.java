package com.cloudwebrtc.webrtc.video.camera;

import static android.hardware.camera2.CaptureRequest.CONTROL_AF_MODE_AUTO;
import static android.hardware.camera2.CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE;
import static android.hardware.camera2.CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO;
import static android.hardware.camera2.CaptureRequest.CONTROL_AF_MODE_OFF;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertThrows;

import android.hardware.Camera;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;

import org.junit.Test;

public class CameraFocusModeTest {
  @Test
  public void camera1RestoresContinuousFocusAfterLock() {
    List<String> modes = Arrays.asList(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE,
        Camera.Parameters.FOCUS_MODE_AUTO, Camera.Parameters.FOCUS_MODE_CONTINUOUS_VIDEO);
    assertEquals(Camera.Parameters.FOCUS_MODE_AUTO, CameraUtils.camera1FocusMode(modes, true));
    assertEquals(Camera.Parameters.FOCUS_MODE_CONTINUOUS_VIDEO, CameraUtils.camera1FocusMode(modes, false));
  }

  @Test
  public void camera2PrefersContinuousVideoAndLocksWithSingleFocus() {
    int[] modes = {CONTROL_AF_MODE_CONTINUOUS_PICTURE, CONTROL_AF_MODE_CONTINUOUS_VIDEO,
        CONTROL_AF_MODE_AUTO};
    assertEquals(CONTROL_AF_MODE_AUTO, CameraUtils.camera2FocusMode(modes, true));
    assertEquals(CONTROL_AF_MODE_CONTINUOUS_VIDEO, CameraUtils.camera2FocusMode(modes, false));
    assertEquals(CONTROL_AF_MODE_CONTINUOUS_PICTURE,
        CameraUtils.camera2FocusMode(new int[]{CONTROL_AF_MODE_CONTINUOUS_PICTURE}, true));
  }

  @Test
  public void fixedFocusCamerasDoNotClaimAutofocusSupport() {
    assertThrows(IllegalArgumentException.class, () -> CameraUtils.camera1FocusMode(
        Collections.singletonList(Camera.Parameters.FOCUS_MODE_FIXED), true));
    assertThrows(IllegalArgumentException.class,
        () -> CameraUtils.camera2FocusMode(new int[]{CONTROL_AF_MODE_OFF}, false));
  }
}

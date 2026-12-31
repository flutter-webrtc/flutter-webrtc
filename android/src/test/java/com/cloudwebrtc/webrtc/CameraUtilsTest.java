package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import com.cloudwebrtc.webrtc.utils.AnyThreadResult;
import com.cloudwebrtc.webrtc.video.camera.CameraUtils;

import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

import org.junit.Test;

public class CameraUtilsTest {
  private static class StrictArguments extends HashMap<String, Object> {
    final Set<Object> readKeys = new HashSet<>();

    @Override
    public Object get(Object key) {
      assertTrue("Dart does not send the argument: " + key, containsKey(key));
      readKeys.add(key);
      return super.get(key);
    }
  }

  private static class RecordingResult implements MethodChannel.Result {
    final List<String> replies = new ArrayList<>();

    @Override
    public void success(Object result) {
      replies.add("success");
    }

    @Override
    public void error(String code, String message, Object details) {
      replies.add("error " + code);
    }

    @Override
    public void notImplemented() {
      replies.add("notImplemented");
    }
  }

  private static StrictArguments arguments(String modeKey) {
    StrictArguments arguments = new StrictArguments();
    arguments.put("trackId", "unknown");
    arguments.put(modeKey, "locked");
    return arguments;
  }

  private final CameraUtils cameraUtils = new CameraUtils(new GetUserMediaImpl(null, null), null);
  private final RecordingResult result = new RecordingResult();

  @Test
  public void setFocusModeReadsTheArgumentsSentByDart() {
    StrictArguments arguments = arguments("focusMode");

    cameraUtils.setFocusMode(new MethodCall("mediaStreamTrackSetFocusMode", arguments), new AnyThreadResult(result));

    assertTrue(arguments.readKeys.contains("focusMode"));
    assertEquals(Arrays.asList("error setFocusMode"), result.replies);
  }

  @Test
  public void setExposureModeAnswersForAnUnknownTrack() {
    StrictArguments arguments = arguments("exposureMode");

    cameraUtils.setExposureMode(new MethodCall("mediaStreamTrackSetExposureMode", arguments), new AnyThreadResult(result));

    assertEquals(Arrays.asList("error setExposureMode"), result.replies);
    assertTrue(arguments.readKeys.contains("exposureMode"));
  }
}

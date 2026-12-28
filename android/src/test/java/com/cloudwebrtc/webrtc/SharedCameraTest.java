package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;

import android.content.Context;

import com.cloudwebrtc.webrtc.GetUserMediaImpl.VideoCapturerInfoEx;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.webrtc.CapturerObserver;
import org.webrtc.SurfaceTextureHelper;
import org.webrtc.VideoCapturer;

/** Two getUserMedia requests for the same camera, the second while it is still opening. */
public class SharedCameraTest {
  private final ExecutorService requests = Executors.newCachedThreadPool();
  private final GetUserMediaImpl getUserMedia = new GetUserMediaImpl(null, null);
  private final CameraEventsHandler camera = new CameraEventsHandler();
  private final FakeCapturer capturer = new FakeCapturer();
  private Future<Boolean> first;
  private Future<Boolean> second;

  @Before
  public void requestTwice() {
    VideoCapturerInfoEx primary = new VideoCapturerInfoEx();
    primary.capturer = capturer;
    primary.cameraEventsHandler = camera;
    getUserMedia.mVideoCapturers.put("first", primary);
    getUserMedia.mVideoCapturers.put("second", GetUserMediaImpl.shareCapturer(primary, "first"));
    camera.onCameraOpening("0");
    first = waitForCamera("first");
    second = waitForCamera("second");
  }

  @After
  public void stop() {
    requests.shutdownNow();
  }

  @Test
  public void bothSucceedOnceTheFirstFrameArrives() throws Exception {
    assertPending(first);
    assertPending(second);

    camera.onFirstFrameAvailable();

    assertTrue(first.get(5, TimeUnit.SECONDS));
    assertTrue(second.get(5, TimeUnit.SECONDS));
  }

  @Test
  public void bothFailWhenTheCameraCannotBeOpened() throws Exception {
    assertPending(second);

    camera.onCameraError("in use");

    assertFalse(first.get(5, TimeUnit.SECONDS));
    assertFalse(second.get(5, TimeUnit.SECONDS));
  }

  @Test
  public void afterAFailureTheCapturerIsReleasedOnceWithTheLastTrack() throws Exception {
    camera.onCameraError("in use");
    assertFalse(first.get(5, TimeUnit.SECONDS));
    assertFalse(second.get(5, TimeUnit.SECONDS));

    getUserMedia.removeVideoCapturer("first");
    assertSecondPromoted();

    getUserMedia.removeVideoCapturer("second");
    assertReleased();
  }

  @Test
  public void aFailedSharedTrackLeavesTheCapturerToTheFirst() {
    camera.onCameraError("in use");

    getUserMedia.removeVideoCapturer("second");
    assertEquals(0, capturer.stopped);
    assertSame(capturer, getUserMedia.mVideoCapturers.get("first").capturer);

    getUserMedia.removeVideoCapturer("first");
    assertReleased();
  }

  @Test
  public void aTrackPromotedWhileOpeningStillGetsTheOutcome() throws Exception {
    getUserMedia.removeVideoCapturer("first");
    assertSecondPromoted();
    assertPending(second);

    camera.onFirstFrameAvailable();
    assertTrue(second.get(5, TimeUnit.SECONDS));

    camera.onCameraClosed();
    getUserMedia.removeVideoCapturer("second");
    assertReleased();
  }

  /** As getUserMedia does, with the handler registered for the track. */
  private Future<Boolean> waitForCamera(String trackId) {
    CameraEventsHandler handler = getUserMedia.mVideoCapturers.get(trackId).cameraEventsHandler;
    return requests.submit(handler::waitForCameraOpen);
  }

  private static void assertPending(Future<Boolean> request) throws Exception {
    try {
      request.get(100, TimeUnit.MILLISECONDS);
    } catch (TimeoutException expected) {
      return;
    }
    throw new AssertionError("completed before the camera opened");
  }

  private void assertSecondPromoted() {
    VideoCapturerInfoEx promoted = getUserMedia.mVideoCapturers.get("second");
    assertNull(promoted.primaryTrackId);
    assertSame(capturer, promoted.capturer);
    assertSame(camera, promoted.cameraEventsHandler);
    assertEquals(0, capturer.stopped);
    assertEquals(0, capturer.disposed);
  }

  private void assertReleased() {
    assertEquals(1, capturer.stopped);
    assertEquals(1, capturer.disposed);
    assertTrue(getUserMedia.mVideoCapturers.isEmpty());
  }

  private static class FakeCapturer implements VideoCapturer {
    int stopped = 0;
    int disposed = 0;

    @Override
    public void initialize(SurfaceTextureHelper helper, Context context, CapturerObserver observer) {}

    @Override
    public void startCapture(int width, int height, int framerate) {}

    @Override
    public void stopCapture() {
      stopped++;
    }

    @Override
    public void changeCaptureFormat(int width, int height, int framerate) {}

    @Override
    public void dispose() {
      disposed++;
    }

    @Override
    public boolean isScreencast() {
      return false;
    }
  }
}

package com.cloudwebrtc.webrtc.video.camera;

import android.app.Activity;
import android.graphics.Rect;
import android.hardware.Camera;
import android.hardware.camera2.CameraCaptureSession;
import android.hardware.camera2.CameraDevice;
import android.hardware.camera2.CaptureRequest;
import android.hardware.camera2.CameraAccessException;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraManager;
import android.hardware.camera2.params.MeteringRectangle;
import android.os.Build;
import android.os.Handler;
import android.util.Log;
import android.util.Range;
import android.util.Size;
import android.view.Surface;

import androidx.annotation.NonNull;
import androidx.annotation.RequiresApi;

import com.cloudwebrtc.webrtc.GetUserMediaImpl;
import com.cloudwebrtc.webrtc.utils.AnyThreadResult;
import com.cloudwebrtc.webrtc.video.VideoCapturerInfo;

import org.webrtc.Camera1Capturer;
import org.webrtc.Camera2Capturer;
import org.webrtc.CameraEnumerationAndroid;
import org.webrtc.HighSpeedCamera2Capturer;

import java.lang.reflect.Field;
import java.util.List;
import java.util.WeakHashMap;

import io.flutter.embedding.engine.systemchannels.PlatformChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public class CameraUtils {
  private static final String TAG = "CameraUtils";
  Activity activity;
  private GetUserMediaImpl getUserMediaImpl;
  private boolean isTorchOn = false;
  private DeviceOrientationManager deviceOrientationManager;
  public CameraUtils(GetUserMediaImpl getUserMediaImpl, Activity activity) {
    this.getUserMediaImpl = getUserMediaImpl;
    this.activity = activity;
    this.deviceOrientationManager = new DeviceOrientationManager(activity, 0);
    // commented out because you cannot register a reciever when the app is terminated
    // because the activity is null?
    // this causes the call to break if the app is terminated
    // the manager seems to end up at handleOrientationChange which does not do
    // anything at the moment so this should be ok

    // TODO: get a proper fix at some point
    // this.deviceOrientationManager.start();
  }

  // Camera controls run on the platform thread. Keep settings local to each
  // capture session so switching cameras never reuses another lens's controls.
  private final WeakHashMap<CameraCaptureSession, CaptureRequest> lastRequests =
      new WeakHashMap<>();

  private static <T> void copyControl(CaptureRequest previous, CaptureRequest.Builder next,
                                      CaptureRequest.Key<T> key) {
    T value = previous.get(key);
    if (value != null) next.set(key, value);
  }

  private CaptureRequest.Builder newRequest(CameraDevice device, CameraCaptureSession session)
      throws CameraAccessException {
    CaptureRequest.Builder next = device.createCaptureRequest(CameraDevice.TEMPLATE_RECORD);
    CaptureRequest previous = lastRequests.get(session);
    if (previous != null) {
      copyControl(previous, next, CaptureRequest.CONTROL_AF_MODE);
      copyControl(previous, next, CaptureRequest.CONTROL_AF_REGIONS);
      copyControl(previous, next, CaptureRequest.CONTROL_AE_LOCK);
      copyControl(previous, next, CaptureRequest.CONTROL_AE_REGIONS);
      copyControl(previous, next, CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE);
      copyControl(previous, next, CaptureRequest.SCALER_CROP_REGION);
      copyControl(previous, next, CaptureRequest.FLASH_MODE);
    }
    return next;
  }

  private void repeat(CameraCaptureSession session, CaptureRequest.Builder builder, Handler handler)
      throws CameraAccessException {
    CaptureRequest request = builder.build();
    session.setRepeatingRequest(request, null, handler);
    lastRequests.put(session, request);
  }

  public void setFocusMode(MethodCall call, AnyThreadResult result) {
    setMode(call, result, true);
  }

  public void setExposureMode(MethodCall call, AnyThreadResult result) {
    setMode(call, result, false);
  }

  private void setMode(MethodCall call, AnyThreadResult result, boolean focus) {
    String method = focus ? "setFocusMode" : "setExposureMode";
    String trackId = call.argument("trackId");
    String mode = call.argument(focus ? "focusMode" : "exposureMode");
    if (!"auto".equals(mode) && !"locked".equals(mode)) {
      resultError(method, "Unsupported mode: " + mode, result);
      return;
    }
    VideoCapturerInfo info = getUserMediaImpl.getCapturerInfo(trackId);
    if (info == null) {
      resultError(method, "Video capturer not found for id: " + trackId, result);
      return;
    }
    boolean locked = "locked".equals(mode);
    try {
      if (info.capturer instanceof Camera2Capturer) {
        setCamera2Mode((Camera2Capturer) info.capturer, focus, locked);
      } else if (info.capturer instanceof Camera1Capturer) {
        Object session = getPrivateProperty(
            Camera1Capturer.class.getSuperclass(), info.capturer, "currentSession");
        if (session == null) throw new IllegalStateException("Camera session is not ready");
        Camera camera = (Camera) getPrivateProperty(session.getClass(), session, "camera");
        setCamera1Mode(camera, focus, locked);
      } else {
        resultError(method, "Video capturer not compatible", result);
        return;
      }
    } catch (NoSuchFieldWithNameException | CameraAccessException | RuntimeException e) {
      resultError(method, e.toString(), result);
      return;
    }
    result.success(null);
  }

  static String camera1FocusMode(List<String> modes, boolean locked) {
    if (modes != null) {
      if (locked && modes.contains(Camera.Parameters.FOCUS_MODE_AUTO)) {
        return Camera.Parameters.FOCUS_MODE_AUTO;
      }
      if (modes.contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_VIDEO)) {
        return Camera.Parameters.FOCUS_MODE_CONTINUOUS_VIDEO;
      }
      if (modes.contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE)) {
        return Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE;
      }
    }
    throw new IllegalArgumentException("Camera does not support the requested focus mode");
  }

  private static void setCamera1Mode(Camera camera, boolean focus, boolean locked) {
    Camera.Parameters params = camera.getParameters();
    if (focus) {
      String mode = camera1FocusMode(params.getSupportedFocusModes(), locked);
      camera.cancelAutoFocus();
      params.setFocusMode(mode);
      camera.setParameters(params);
      if (locked) camera.autoFocus(null);
    } else if (params.isAutoExposureLockSupported()) {
      params.setAutoExposureLock(locked);
      camera.setParameters(params);
    } else if (locked) {
      throw new IllegalArgumentException("Camera does not support exposure lock");
    }
  }

  static int camera2FocusMode(int[] modes, boolean locked) {
    if (modes != null) {
      int continuous = CaptureRequest.CONTROL_AF_MODE_OFF;
      for (int mode : modes) {
        if (locked && mode == CaptureRequest.CONTROL_AF_MODE_AUTO) return mode;
        if (mode == CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO ||
            (mode == CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE &&
             continuous == CaptureRequest.CONTROL_AF_MODE_OFF)) {
          continuous = mode;
        }
      }
      if (continuous != CaptureRequest.CONTROL_AF_MODE_OFF) return continuous;
    }
    throw new IllegalArgumentException("Camera does not support the requested focus mode");
  }

  private void setCamera2Mode(Camera2Capturer capturer, boolean focus, boolean locked)
      throws NoSuchFieldWithNameException, CameraAccessException {
    Object session = getPrivateProperty(Camera2Capturer.class.getSuperclass(), capturer, "currentSession");
    if (session == null) throw new IllegalStateException("Camera session is not ready");
    Class<?> type = session.getClass();
    CameraManager manager = (CameraManager) getPrivateProperty(
        Camera2Capturer.class, capturer, "cameraManager");
    CameraCaptureSession capture = (CameraCaptureSession) getPrivateProperty(type, session, "captureSession");
    CameraDevice device = (CameraDevice) getPrivateProperty(type, session, "cameraDevice");
    Handler handler = (Handler) getPrivateProperty(type, session, "cameraThreadHandler");
    Surface surface = (Surface) getPrivateProperty(type, session, "surface");
    CameraEnumerationAndroid.CaptureFormat format = (CameraEnumerationAndroid.CaptureFormat)
        getPrivateProperty(type, session, "captureFormat");
    int factor = (int) getPrivateProperty(type, session, "fpsUnitFactor");
    CameraCharacteristics characteristics = manager.getCameraCharacteristics(device.getId());
    CaptureRequest.Builder builder = newRequest(device, capture);
    if (focus) {
      int[] modes = characteristics.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES);
      builder.set(CaptureRequest.CONTROL_AF_MODE, camera2FocusMode(modes, locked));
    } else {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
          !Boolean.TRUE.equals(characteristics.get(CameraCharacteristics.CONTROL_AE_LOCK_AVAILABLE))) {
        if (locked) throw new IllegalArgumentException("Camera does not support exposure lock");
        return;
      }
      builder.set(CaptureRequest.CONTROL_AE_LOCK, locked);
    }
    builder.set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE,
        new Range<>(format.framerate.min / factor, format.framerate.max / factor));
    builder.addTarget(surface);
    repeat(capture, builder, handler);
    if (focus) {
      // An AF trigger belongs to a single frame, never to the repeating request.
      builder.set(CaptureRequest.CONTROL_AF_TRIGGER, locked
          ? CaptureRequest.CONTROL_AF_TRIGGER_START : CaptureRequest.CONTROL_AF_TRIGGER_CANCEL);
      capture.capture(builder.build(), null, handler);
    }
  }

  public void setFocusPoint(MethodCall call, Point focusPoint, AnyThreadResult result) {
    String trackId = call.argument("trackId");
    String mode = call.argument("mode");
    VideoCapturerInfo info = getUserMediaImpl.getCapturerInfo(trackId);
    if (info == null) {
      resultError("setFocusPoint", "Video capturer not found for id: " + trackId, result);
      return;
    }

    if (info.capturer instanceof Camera2Capturer) {
      CameraCaptureSession captureSession;
      CameraDevice cameraDevice;
      CameraEnumerationAndroid.CaptureFormat captureFormat;
      int fpsUnitFactor;
      Surface surface;
      Handler cameraThreadHandler;
      CameraManager manager;

      try {
        Object session =
                getPrivateProperty(
                        Camera2Capturer.class.getSuperclass(), info.capturer, "currentSession");
        manager =
                (CameraManager)
                        getPrivateProperty(Camera2Capturer.class, info.capturer, "cameraManager");
        captureSession =
                (CameraCaptureSession)
                        getPrivateProperty(session.getClass(), session, "captureSession");
        cameraDevice =
                (CameraDevice) getPrivateProperty(session.getClass(), session, "cameraDevice");
        captureFormat =
                (CameraEnumerationAndroid.CaptureFormat) getPrivateProperty(session.getClass(), session, "captureFormat");
        fpsUnitFactor = (int) getPrivateProperty(session.getClass(), session, "fpsUnitFactor");
        surface = (Surface) getPrivateProperty(session.getClass(), session, "surface");
        cameraThreadHandler =
                (Handler) getPrivateProperty(session.getClass(), session, "cameraThreadHandler");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera2Capturer class have changed
        resultError("setFocusPoint", "[setFocusPoint] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      try {
        final CameraCharacteristics cameraCharacteristics = manager.getCameraCharacteristics(cameraDevice.getId());
        final CaptureRequest.Builder captureRequestBuilder =
                newRequest(cameraDevice, captureSession);
        MeteringRectangle focusRectangle = null;
        Size cameraBoundaries = CameraRegionUtils.getCameraBoundaries(cameraCharacteristics, captureRequestBuilder);
        PlatformChannel.DeviceOrientation orientation = deviceOrientationManager.getLastUIOrientation();
        focusRectangle =
                convertPointToMeteringRectangle(cameraBoundaries, focusPoint.x, focusPoint.y, orientation);

        captureRequestBuilder.set(
                CaptureRequest.CONTROL_AF_REGIONS,
                captureRequestBuilder == null ? null : new MeteringRectangle[] {focusRectangle});
        captureRequestBuilder.addTarget(surface);
        repeat(captureSession, captureRequestBuilder, cameraThreadHandler);
      } catch (CameraAccessException e) {
        // Should never happen since we are already accessing the camera
        throw new RuntimeException(e);
      }


      result.success(null);
      return;
    }

    if (info.capturer instanceof Camera1Capturer) {
      Camera camera;
      try {
        Object session =
                getPrivateProperty(
                        Camera1Capturer.class.getSuperclass(), info.capturer, "currentSession");
        camera = (Camera) getPrivateProperty(session.getClass(), session, "camera");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera1Capturer class have changed
        resultError("setFocusPoint", "[setFocusPoint] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      Camera.Parameters params = camera.getParameters();
      params.setFlashMode(
              isTorchOn ? Camera.Parameters.FLASH_MODE_TORCH : Camera.Parameters.FLASH_MODE_OFF);
      params.setFocusAreas(null);

      result.success(null);
      return;
    }

    if (info.capturer instanceof HighSpeedCamera2Capturer) {
      // The high-speed session is not reachable from here; a tap is only a
      // hint, so ignore it instead of failing.
      Log.d(TAG, "[setFocusPoint] ignored for HighSpeedCamera2Capturer");
      result.success(null);
      return;
    }
    resultError("setFocusPoint", "[setFocusPoint] Video capturer not compatible", result);
  }

  public void setExposurePoint(MethodCall call,Point exposurePoint,  AnyThreadResult result) {
    String trackId = call.argument("trackId");
    String mode = call.argument("mode");
    VideoCapturerInfo info = getUserMediaImpl.getCapturerInfo(trackId);
    if (info == null) {
      resultError("setExposurePoint", "Video capturer not found for id: " + trackId, result);
      return;
    }

    if (info.capturer instanceof Camera2Capturer) {
      CameraCaptureSession captureSession;
      CameraDevice cameraDevice;
      CameraEnumerationAndroid.CaptureFormat captureFormat;
      int fpsUnitFactor;
      Surface surface;
      Handler cameraThreadHandler;
      CameraManager manager;

      try {
        Object session =
                getPrivateProperty(
                        Camera2Capturer.class.getSuperclass(), info.capturer, "currentSession");
        manager =
                (CameraManager)
                        getPrivateProperty(Camera2Capturer.class, info.capturer, "cameraManager");
        captureSession =
                (CameraCaptureSession)
                        getPrivateProperty(session.getClass(), session, "captureSession");
        cameraDevice =
                (CameraDevice) getPrivateProperty(session.getClass(), session, "cameraDevice");
        captureFormat =
                (CameraEnumerationAndroid.CaptureFormat) getPrivateProperty(session.getClass(), session, "captureFormat");
        fpsUnitFactor = (int) getPrivateProperty(session.getClass(), session, "fpsUnitFactor");
        surface = (Surface) getPrivateProperty(session.getClass(), session, "surface");
        cameraThreadHandler =
                (Handler) getPrivateProperty(session.getClass(), session, "cameraThreadHandler");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera2Capturer class have changed
        resultError("setExposurePoint", "[setExposurePoint] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      try {
        final CameraCharacteristics cameraCharacteristics = manager.getCameraCharacteristics(cameraDevice.getId());
        final CaptureRequest.Builder captureRequestBuilder =
                newRequest(cameraDevice, captureSession);

        if(CameraRegionUtils.getControlMaxRegionsAutoExposure(cameraCharacteristics) <= 0) {
          resultError("setExposurePoint", "[setExposurePoint] Camera does not support auto exposure", result);
          return;
        }

        MeteringRectangle exposureRectangle = null;
        Size cameraBoundaries = CameraRegionUtils.getCameraBoundaries(cameraCharacteristics, captureRequestBuilder);
        PlatformChannel.DeviceOrientation orientation = deviceOrientationManager.getLastUIOrientation();
        exposureRectangle =
                convertPointToMeteringRectangle(cameraBoundaries, exposurePoint.x, exposurePoint.y, orientation);
        if (exposureRectangle != null) {
          captureRequestBuilder.set(
                  CaptureRequest.CONTROL_AE_REGIONS, new MeteringRectangle[] {exposureRectangle});
        } else {
          MeteringRectangle[] defaultRegions = captureRequestBuilder.get(CaptureRequest.CONTROL_AE_REGIONS);
          captureRequestBuilder.set(CaptureRequest.CONTROL_AE_REGIONS, defaultRegions);
        }

        captureRequestBuilder.addTarget(surface);
        repeat(captureSession, captureRequestBuilder, cameraThreadHandler);
      } catch (CameraAccessException e) {
        // Should never happen since we are already accessing the camera
        throw new RuntimeException(e);
      }


      result.success(null);
      return;
    }

    if (info.capturer instanceof Camera1Capturer) {
      Camera camera;
      try {
        Object session =
                getPrivateProperty(
                        Camera1Capturer.class.getSuperclass(), info.capturer, "currentSession");
        camera = (Camera) getPrivateProperty(session.getClass(), session, "camera");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera1Capturer class have changed
        resultError("setExposurePoint", "[setExposurePoint] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      Camera.Parameters params = camera.getParameters();
      params.setFlashMode(
              isTorchOn ? Camera.Parameters.FLASH_MODE_TORCH : Camera.Parameters.FLASH_MODE_OFF);
      params.setFocusAreas(null);

      result.success(null);
      return;
    }

    if (info.capturer instanceof HighSpeedCamera2Capturer) {
      // See setFocusPoint: a tap is only a hint, so ignore it.
      Log.d(TAG, "[setExposurePoint] ignored for HighSpeedCamera2Capturer");
      result.success(null);
      return;
    }
    resultError("setExposurePoint", "[setExposurePoint] Video capturer not compatible", result);
  }

  public void hasTorch(String trackId, MethodChannel.Result result) {
    VideoCapturerInfo info = getUserMediaImpl.getCapturerInfo(trackId);
    if (info == null) {
      resultError("hasTorch", "Video capturer not found for id: " + trackId, result);
      return;
    }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP && info.capturer instanceof Camera2Capturer) {
      CameraManager manager;
      CameraDevice cameraDevice;

      try {
        Object session =
                getPrivateProperty(
                        Camera2Capturer.class.getSuperclass(), info.capturer, "currentSession");
        manager =
                (CameraManager)
                        getPrivateProperty(Camera2Capturer.class, info.capturer, "cameraManager");
        cameraDevice =
                (CameraDevice) getPrivateProperty(session.getClass(), session, "cameraDevice");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera2Capturer class have changed
        resultError("hasTorch", "[TORCH] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      boolean flashIsAvailable;
      try {
        CameraCharacteristics characteristics =
                manager.getCameraCharacteristics(cameraDevice.getId());
        flashIsAvailable = characteristics.get(CameraCharacteristics.FLASH_INFO_AVAILABLE);
      } catch (CameraAccessException e) {
        // Should never happen since we are already accessing the camera
        throw new RuntimeException(e);
      }

      result.success(flashIsAvailable);
      return;
    }

    if (info.capturer instanceof Camera1Capturer) {
      Camera camera;

      try {
        Object session =
                getPrivateProperty(
                        Camera1Capturer.class.getSuperclass(), info.capturer, "currentSession");
        camera = (Camera) getPrivateProperty(session.getClass(), session, "camera");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera1Capturer class have changed
        resultError("hasTorch", "[TORCH] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      Camera.Parameters params = camera.getParameters();
      List<String> supportedModes = params.getSupportedFlashModes();

      result.success(
              supportedModes != null && supportedModes.contains(Camera.Parameters.FLASH_MODE_TORCH));
      return;
    }

    resultError("hasTorch", "[TORCH] Video capturer not compatible", result);
  }

  @RequiresApi(api = Build.VERSION_CODES.LOLLIPOP)
  public void setZoom(String trackId, double zoomLevel, MethodChannel.Result result) {
    VideoCapturerInfo info = getUserMediaImpl.getCapturerInfo(trackId);
    if (info == null) {
      resultError("setZoom", "Video capturer not found for id: " + trackId, result);
      return;
    }

    if (info.capturer instanceof Camera2Capturer) {
      CameraCaptureSession captureSession;
      CameraDevice cameraDevice;
      CameraEnumerationAndroid.CaptureFormat captureFormat;
      int fpsUnitFactor;
      Surface surface;
      Handler cameraThreadHandler;
      CameraManager manager;

      try {
        Object session =
                getPrivateProperty(
                        Camera2Capturer.class.getSuperclass(), info.capturer, "currentSession");
        manager =
                (CameraManager)
                        getPrivateProperty(Camera2Capturer.class, info.capturer, "cameraManager");
        captureSession =
                (CameraCaptureSession)
                        getPrivateProperty(session.getClass(), session, "captureSession");
        cameraDevice =
                (CameraDevice) getPrivateProperty(session.getClass(), session, "cameraDevice");
        captureFormat =
                (CameraEnumerationAndroid.CaptureFormat) getPrivateProperty(session.getClass(), session, "captureFormat");
        fpsUnitFactor = (int) getPrivateProperty(session.getClass(), session, "fpsUnitFactor");
        surface = (Surface) getPrivateProperty(session.getClass(), session, "surface");
        cameraThreadHandler =
                (Handler) getPrivateProperty(session.getClass(), session, "cameraThreadHandler");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera2Capturer class have changed
        resultError("setZoom", "[ZOOM] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      try {
        final CaptureRequest.Builder captureRequestBuilder =
                newRequest(cameraDevice, captureSession);

        final CameraCharacteristics cameraCharacteristics = manager.getCameraCharacteristics(cameraDevice.getId());
        final Rect rect = cameraCharacteristics.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE);
        final double maxZoomLevel = cameraCharacteristics.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM);

        final double desiredZoomLevel = Math.max(1.0, Math.min(zoomLevel, maxZoomLevel));

        float ratio = 1.0f / (float)desiredZoomLevel;

        if (rect != null) {
          int croppedWidth = rect.width() - Math.round((float) rect.width() * ratio);
          int croppedHeight = rect.height() - Math.round((float) rect.height() * ratio);
          final Rect desiredRegion = new Rect(croppedWidth / 2, croppedHeight / 2, rect.width() - croppedWidth / 2, rect.height() - croppedHeight / 2);
          captureRequestBuilder.set(CaptureRequest.SCALER_CROP_REGION, desiredRegion);
        }

        captureRequestBuilder.set(
                CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE,
                new Range<>(
                        captureFormat.framerate.min / fpsUnitFactor,
                        captureFormat.framerate.max / fpsUnitFactor));
        captureRequestBuilder.set(
                CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON);
        captureRequestBuilder.addTarget(surface);
        repeat(captureSession, captureRequestBuilder, cameraThreadHandler);
      } catch (CameraAccessException e) {
        // Should never happen since we are already accessing the camera
        throw new RuntimeException(e);
      }


      result.success(null);
      return;
    }

    if (info.capturer instanceof Camera1Capturer) {
      Camera camera;
      try {
        Object session =
                getPrivateProperty(
                        Camera1Capturer.class.getSuperclass(), info.capturer, "currentSession");
        camera = (Camera) getPrivateProperty(session.getClass(), session, "camera");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera1Capturer class have changed
        resultError("setZoom", "[ZOOM] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      Camera.Parameters params = camera.getParameters();
      params.setFlashMode(
              isTorchOn ? Camera.Parameters.FLASH_MODE_TORCH : Camera.Parameters.FLASH_MODE_OFF);
      if(params.isZoomSupported()) {
        int maxZoom = params.getMaxZoom();
        double desiredZoom = Math.max(0, Math.min(zoomLevel, maxZoom));
        params.setZoom((int)desiredZoom);
        result.success(null);
        return;
      }
    }
    resultError("setZoom", "[ZOOM] Video capturer not compatible", result);
  }

  @RequiresApi(api = Build.VERSION_CODES.LOLLIPOP)
  public void setTorch(String trackId, boolean torch, MethodChannel.Result result) {
    VideoCapturerInfo info = getUserMediaImpl.getCapturerInfo(trackId);
    if (info == null) {
      resultError("setTorch", "Video capturer not found for id: " + trackId, result);
      return;
    }
    if (info.capturer instanceof Camera2Capturer) {
      CameraCaptureSession captureSession;
      CameraDevice cameraDevice;
      CameraEnumerationAndroid.CaptureFormat captureFormat;
      int fpsUnitFactor;
      Surface surface;
      Handler cameraThreadHandler;

      try {
        Object session =
                getPrivateProperty(
                        Camera2Capturer.class.getSuperclass(), info.capturer, "currentSession");
        CameraManager manager =
                (CameraManager)
                        getPrivateProperty(Camera2Capturer.class, info.capturer, "cameraManager");
        captureSession =
                (CameraCaptureSession)
                        getPrivateProperty(session.getClass(), session, "captureSession");
        cameraDevice =
                (CameraDevice) getPrivateProperty(session.getClass(), session, "cameraDevice");
        captureFormat =
                (CameraEnumerationAndroid.CaptureFormat) getPrivateProperty(session.getClass(), session, "captureFormat");
        fpsUnitFactor = (int) getPrivateProperty(session.getClass(), session, "fpsUnitFactor");
        surface = (Surface) getPrivateProperty(session.getClass(), session, "surface");
        cameraThreadHandler =
                (Handler) getPrivateProperty(session.getClass(), session, "cameraThreadHandler");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera2Capturer class have changed
        resultError("setTorch", "[TORCH] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      try {
        final CaptureRequest.Builder captureRequestBuilder =
                newRequest(cameraDevice, captureSession);
        captureRequestBuilder.set(
                CaptureRequest.FLASH_MODE,
                torch ? CaptureRequest.FLASH_MODE_TORCH : CaptureRequest.FLASH_MODE_OFF);
        captureRequestBuilder.set(
                CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE,
                new Range<>(
                        captureFormat.framerate.min / fpsUnitFactor,
                        captureFormat.framerate.max / fpsUnitFactor));
        captureRequestBuilder.set(
                CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON);
        captureRequestBuilder.addTarget(surface);
        repeat(captureSession, captureRequestBuilder, cameraThreadHandler);
      } catch (CameraAccessException e) {
        // Should never happen since we are already accessing the camera
        throw new RuntimeException(e);
      }

      result.success(null);
      isTorchOn = torch;
      return;
    }

    if (info.capturer instanceof Camera1Capturer) {
      Camera camera;
      try {
        Object session =
                getPrivateProperty(
                        Camera1Capturer.class.getSuperclass(), info.capturer, "currentSession");
        camera = (Camera) getPrivateProperty(session.getClass(), session, "camera");
      } catch (NoSuchFieldWithNameException e) {
        // Most likely the upstream Camera1Capturer class have changed
        resultError("setTorch", "[TORCH] Failed to get `" + e.fieldName + "` from `" + e.className + "`", result);
        return;
      }

      Camera.Parameters params = camera.getParameters();
      params.setFlashMode(
              torch ? Camera.Parameters.FLASH_MODE_TORCH : Camera.Parameters.FLASH_MODE_OFF);
      camera.setParameters(params);

      result.success(null);
      isTorchOn = torch;
      return;
    }
    resultError("setTorch", "[TORCH] Video capturer not compatible", result);
  }


  private class NoSuchFieldWithNameException extends NoSuchFieldException {

    String className;
    String fieldName;

    NoSuchFieldWithNameException(String className, String fieldName, NoSuchFieldException e) {
      super(e.getMessage());
      this.className = className;
      this.fieldName = fieldName;
    }
  }
  static private void resultError(String method, String error, MethodChannel.Result result) {
    String errorMsg = method + "(): " + error;
    result.error(method, errorMsg, null);
    Log.d(TAG, errorMsg);
  }
  private Object getPrivateProperty(Class klass, Object object, String fieldName)
          throws NoSuchFieldWithNameException {
    try {
      Field field = klass.getDeclaredField(fieldName);
      field.setAccessible(true);
      return field.get(object);
    } catch (NoSuchFieldException e) {
      throw new NoSuchFieldWithNameException(klass.getName(), fieldName, e);
    } catch (IllegalAccessException e) {
      // Should never happen since we are calling `setAccessible(true)`
      throw new RuntimeException(e);
    }
  }
  @NonNull
  public static MeteringRectangle convertPointToMeteringRectangle(
          @NonNull Size boundaries,
          double x,
          double y,
          @NonNull PlatformChannel.DeviceOrientation orientation) {
    assert (boundaries.getWidth() > 0 && boundaries.getHeight() > 0);
    assert (x >= 0 && x <= 1);
    assert (y >= 0 && y <= 1);
    // Rotate the coordinates to match the device orientation.
    double oldX = x, oldY = y;
    switch (orientation) {
      case PORTRAIT_UP: // 90 ccw.
        y = 1 - oldX;
        x = oldY;
        break;
      case PORTRAIT_DOWN: // 90 cw.
        x = 1 - oldY;
        y = oldX;
        break;
      case LANDSCAPE_LEFT:
        // No rotation required.
        break;
      case LANDSCAPE_RIGHT: // 180.
        x = 1 - x;
        y = 1 - y;
        break;
    }
    // Interpolate the target coordinate.
    int targetX = (int) Math.round(x * ((double) (boundaries.getWidth() - 1)));
    int targetY = (int) Math.round(y * ((double) (boundaries.getHeight() - 1)));
    // Determine the dimensions of the metering rectangle (10th of the viewport).
    int targetWidth = (int) Math.round(((double) boundaries.getWidth()) / 10d);
    int targetHeight = (int) Math.round(((double) boundaries.getHeight()) / 10d);
    // Adjust target coordinate to represent top-left corner of metering rectangle.
    targetX -= targetWidth / 2;
    targetY -= targetHeight / 2;
    // Adjust target coordinate as to not fall out of bounds.
    if (targetX < 0) {
      targetX = 0;
    }
    if (targetY < 0) {
      targetY = 0;
    }
    int maxTargetX = boundaries.getWidth() - 1 - targetWidth;
    int maxTargetY = boundaries.getHeight() - 1 - targetHeight;
    if (targetX > maxTargetX) {
      targetX = maxTargetX;
    }
    if (targetY > maxTargetY) {
      targetY = maxTargetY;
    }
    // Build the metering rectangle.
    return MeteringRectangleFactory.create(targetX, targetY, targetWidth, targetHeight, 1);
  }

  static class MeteringRectangleFactory {
    public static MeteringRectangle create(
            int x, int y, int width, int height, int meteringWeight) {
      return new MeteringRectangle(x, y, width, height, meteringWeight);
    }
  }
}


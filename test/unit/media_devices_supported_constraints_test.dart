import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_webrtc/flutter_webrtc.dart';

Map<String, bool> _toMap(MediaTrackSupportedConstraints c) => {
      'aspectRatio': c.aspectRatio,
      'autoGainControl': c.autoGainControl,
      'brightness': c.brightness,
      'channelCount': c.channelCount,
      'colorTemperature': c.colorTemperature,
      'contrast': c.contrast,
      'deviceId': c.deviceId,
      'echoCancellation': c.echoCancellation,
      'exposureCompensation': c.exposureCompensation,
      'exposureMode': c.exposureMode,
      'exposureTime': c.exposureTime,
      'facingMode': c.facingMode,
      'focusDistance': c.focusDistance,
      'focusMode': c.focusMode,
      'frameRate': c.frameRate,
      'groupId': c.groupId,
      'height': c.height,
      'iso': c.iso,
      'latency': c.latency,
      'noiseSuppression': c.noiseSuppression,
      'pan': c.pan,
      'pointsOfInterest': c.pointsOfInterest,
      'resizeMode': c.resizeMode,
      'sampleRate': c.sampleRate,
      'sampleSize': c.sampleSize,
      'saturation': c.saturation,
      'sharpness': c.sharpness,
      'tilt': c.tilt,
      'torch': c.torch,
      'whiteBalanceMode': c.whiteBalanceMode,
      'width': c.width,
      'zoom': c.zoom,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final methodChannel = MethodChannel('FlutterWebRTC.Method');
  final eventChannel = MethodChannel('FlutterWebRTC.Event');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    methodChannel.setMockMethodCallHandler((MethodCall methodCall) async {
      calls.add(methodCall);
      return null;
    });
    eventChannel.setMockMethodCallHandler((MethodCall methodCall) async {
      return null;
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    methodChannel.setMockMethodCallHandler(null);
    eventChannel.setMockMethodCallHandler(null);
  });

  const mobileAndMacOS = {
    'width',
    'height',
    'frameRate',
    'deviceId',
    'facingMode',
  };
  const windowsAndLinux = {
    'width',
    'height',
    'frameRate',
    'echoCancellation',
    'noiseSuppression',
    'autoGainControl',
  };

  const expected = {
    TargetPlatform.android: mobileAndMacOS,
    TargetPlatform.iOS: mobileAndMacOS,
    TargetPlatform.macOS: mobileAndMacOS,
    TargetPlatform.windows: windowsAndLinux,
    TargetPlatform.linux: windowsAndLinux,
  };

  expected.forEach((platform, supported) {
    test('getSupportedConstraints on ${platform.name}', () async {
      debugDefaultTargetPlatformOverride = platform;

      final constraints =
          _toMap(navigator.mediaDevices.getSupportedConstraints());
      await pumpEventQueue();

      expect(constraints, hasLength(32));
      expect(
        {
          for (final entry in constraints.entries)
            if (entry.value) entry.key
        },
        supported,
      );
      expect(calls, isEmpty);
    });
  });
}

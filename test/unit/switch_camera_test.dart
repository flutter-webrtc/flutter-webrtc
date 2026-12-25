import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_webrtc/src/native/media_stream_track_impl.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('FlutterWebRTC.Method');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'initialize') return null;
      calls.add(call);
      return true;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('switchCamera only calls the native method on native platforms',
      () async {
    final track =
        MediaStreamTrackNative('track-1', 'camera', 'video', true, 'local');

    expect(await Helper.switchCamera(track), isTrue);
    expect(calls, [
      isMethodCall('mediaStreamTrackSwitchCamera',
          arguments: {'trackId': 'track-1'}),
    ]);
  });
}

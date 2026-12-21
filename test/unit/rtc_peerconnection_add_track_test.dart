import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_webrtc/src/native/media_stream_impl.dart';
import 'package:flutter_webrtc/src/native/media_stream_track_impl.dart';
import 'package:flutter_webrtc/src/native/rtc_peerconnection_impl.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('FlutterWebRTC.Method');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final track = MediaStreamTrackNative('track-1', 'mic', 'audio', true, 'pc-1');
  final addTrackCalls = <Map<dynamic, dynamic>>[];

  setUp(() {
    addTrackCalls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'addTrack') return null;
      addTrackCalls.add(call.arguments);
      return <dynamic, dynamic>{
        'senderId': 'sender-1',
        'ownsTrack': true,
        'track': <dynamic, dynamic>{},
        'rtpParameters': <dynamic, dynamic>{
          'transactionId': '',
          'codecs': <dynamic>[],
          'headerExtensions': <dynamic>[],
          'encodings': <dynamic>[],
          'rtcp': <dynamic, dynamic>{'cname': 'cname', 'reducedSize': false},
        },
      };
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  // The native side reads every entry of streamIds as a string, so a null entry
  // crashes the app.
  test('addTrack without a stream sends an empty list of stream ids', () async {
    final sender = await RTCPeerConnectionNative('pc-1', {}).addTrack(track);

    expect(sender.senderId, 'sender-1');
    expect(addTrackCalls.single['streamIds'], isEmpty);
  });

  test('addTrack with a stream sends the id of that stream', () async {
    await RTCPeerConnectionNative('pc-1', {})
        .addTrack(track, MediaStreamNative('stream-1', 'local'));

    expect(addTrackCalls.single['streamIds'], ['stream-1']);
  });
}

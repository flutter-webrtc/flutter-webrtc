import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_webrtc/src/native/rtc_peerconnection_impl.dart';

void main() {
  test('a nativeError event becomes a FlutterError report', () {
    final details = RTCPeerConnectionNative.nativeErrorDetails({
      'event': 'nativeError',
      'where': 'onAddTrack',
      'error':
          'java.lang.IllegalStateException: RtpTransceiver has been disposed.',
      'stack': 'at org.webrtc.RtpTransceiver.checkRtpTransceiverExists',
    });
    final e = details.exception as PlatformException;
    expect(e.code, 'peerConnectionObserver');
    expect(e.message,
        'onAddTrack: java.lang.IllegalStateException: RtpTransceiver has been disposed.');
    expect(e.stacktrace, contains('checkRtpTransceiverExists'));
    expect(details.library, 'flutter_webrtc');
  });

  test('a nativeError event without details still reports', () {
    final details =
        RTCPeerConnectionNative.nativeErrorDetails({'event': 'nativeError'});
    expect((details.exception as PlatformException).message, 'callback: null');
  });
}

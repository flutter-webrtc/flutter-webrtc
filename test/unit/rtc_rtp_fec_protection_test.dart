import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_webrtc/src/native/rtc_dtmf_sender_impl.dart';
import 'package:flutter_webrtc/src/native/rtc_rtp_sender_impl.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const peerConnectionId = 'pc-fec-test';
  const senderId = 'sender-fec-test';
  final methodChannel = MethodChannel('FlutterWebRTC.Method');

  final calls = <MethodCall>[];
  Object? getResponse;

  RTCRtpSenderNative sender() => RTCRtpSenderNative(
        senderId,
        null,
        RTCDTMFSenderNative(peerConnectionId, senderId),
        RTCRtpParameters(),
        false,
        peerConnectionId,
      );

  setUp(() {
    calls.clear();
    getResponse = null;
    methodChannel.setMockMethodCallHandler((MethodCall methodCall) async {
      calls.add(methodCall);
      if (methodCall.method == 'rtpSenderGetFecProtection') {
        return getResponse;
      }
      return null;
    });
  });

  tearDown(() {
    methodChannel.setMockMethodCallHandler(null);
  });

  group('RTCRtpFecProtection', () {
    test('defaults to adaptive', () {
      expect(const RTCRtpFecProtection().toMap(), {
        'mode': 'adaptive',
        'protectionFactor': 0.0,
      });
    });

    test('round-trips through its map', () {
      const protection = RTCRtpFecProtection(
        mode: RTCFecProtectionMode.minimum,
        protectionFactor: 0.25,
        keyFrameProtectionFactor: 0.5,
        maxFecFrames: 3,
      );
      expect(RTCRtpFecProtection.fromMap(protection.toMap()), protection);
    });

    test('accepts integer factors from the platform', () {
      expect(
        RTCRtpFecProtection.fromMap({'mode': 'fixed', 'protectionFactor': 1}),
        const RTCRtpFecProtection(
            mode: RTCFecProtectionMode.fixed, protectionFactor: 1.0),
      );
    });
  });

  group('Helper.setFecProtection', () {
    test('sends the protection for the sender', () async {
      await Helper.setFecProtection(
        sender(),
        const RTCRtpFecProtection(
            mode: RTCFecProtectionMode.fixed, protectionFactor: 0.35),
      );

      final call =
          calls.singleWhere((c) => c.method == 'rtpSenderSetFecProtection');
      expect(call.arguments, {
        'peerConnectionId': peerConnectionId,
        'rtpSenderId': senderId,
        'fecProtection': {'mode': 'fixed', 'protectionFactor': 0.35},
      });
    });

    test('sends null to restore the default', () async {
      await Helper.setFecProtection(sender(), null);

      final call =
          calls.singleWhere((c) => c.method == 'rtpSenderSetFecProtection');
      expect((call.arguments as Map)['fecProtection'], isNull);
    });
  });

  group('Helper.getFecProtection', () {
    test('parses the protection the platform returns', () async {
      getResponse = {
        'fecProtection': {'mode': 'disabled', 'protectionFactor': 0.0},
      };

      expect(
        await Helper.getFecProtection(sender()),
        const RTCRtpFecProtection(mode: RTCFecProtectionMode.disabled),
      );
    });

    test('returns null when none was set', () async {
      getResponse = {'fecProtection': null};

      expect(await Helper.getFecProtection(sender()), isNull);
    });
  });

  group('validation', () {
    for (final entry in <String, RTCRtpFecProtection>{
      'protectionFactor above 1': const RTCRtpFecProtection(
          mode: RTCFecProtectionMode.fixed, protectionFactor: 1.5),
      'negative protectionFactor':
          const RTCRtpFecProtection(protectionFactor: -0.1),
      'NaN protectionFactor': const RTCRtpFecProtection(
          mode: RTCFecProtectionMode.fixed, protectionFactor: double.nan),
      'keyFrameProtectionFactor above 1':
          const RTCRtpFecProtection(keyFrameProtectionFactor: 2.0),
      'maxFecFrames of 0': const RTCRtpFecProtection(maxFecFrames: 0),
      'maxFecFrames that wraps to 1 in 32 bits':
          const RTCRtpFecProtection(maxFecFrames: 0x100000001),
    }.entries) {
      test('rejects ${entry.key} without calling the platform', () async {
        await expectLater(
          Helper.setFecProtection(sender(), entry.value),
          throwsArgumentError,
        );
        expect(calls, isEmpty);
      });
    }

    test('accepts the range limits', () async {
      await Helper.setFecProtection(
        sender(),
        const RTCRtpFecProtection(
          mode: RTCFecProtectionMode.fixed,
          protectionFactor: 1.0,
          keyFrameProtectionFactor: 0.0,
          maxFecFrames: 6,
        ),
      );
      expect(calls, hasLength(1));
    });
  });

  group('non-native senders', () {
    test('setFecProtection fails through the returned future', () async {
      final future =
          Helper.setFecProtection(_FakeSender(), const RTCRtpFecProtection());
      await expectLater(future, throwsUnsupportedError);
      expect(calls, isEmpty);
    });

    test('getFecProtection fails through the returned future', () async {
      final future = Helper.getFecProtection(_FakeSender());
      await expectLater(future, throwsUnsupportedError);
      expect(calls, isEmpty);
    });
  });
}

// Stands in for the web sender, which has no FEC protection API.
class _FakeSender implements RTCRtpSender {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

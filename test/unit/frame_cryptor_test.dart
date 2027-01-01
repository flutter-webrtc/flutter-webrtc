import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:webrtc_interface/webrtc_interface.dart';

import 'package:flutter_webrtc/src/native/frame_cryptor_impl.dart';
import 'package:flutter_webrtc/src/native/rtc_rtp_receiver_impl.dart';
import 'package:flutter_webrtc/src/native/rtc_rtp_transceiver_impl.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('FlutterWebRTC.Method');

  final parameters = <String, dynamic>{
    'encodings': <dynamic>[],
    'headerExtensions': <dynamic>[],
    'codecs': <dynamic>[],
    'rtcp': <String, dynamic>{'cname': '', 'reducedSize': false},
  };

  Map<String, dynamic> receiverMap({Map<String, dynamic>? track}) =>
      <String, dynamic>{
        'receiverId': 'TR_shared',
        'track': track ??
            <String, dynamic>{
              'id': 'TR_shared',
              'label': '',
              'kind': 'video',
              'enabled': true,
            },
        'rtpParameters': parameters,
      };

  Map<String, dynamic> transceiverMap(String transceiverId) =>
      <String, dynamic>{
        'transceiverId': transceiverId,
        'direction': 'recvonly',
        'mid': '1',
        'sender': <String, dynamic>{
          'senderId': 'sender-$transceiverId',
          'track': <String, dynamic>{},
          'rtpParameters': parameters,
          'ownsTrack': false,
        },
        'receiver': receiverMap(),
      };

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('fromMap keeps transceiverId when track map is empty', () {
    final receiver = RTCRtpReceiverNative.fromMap(
      receiverMap(track: <String, dynamic>{}),
      peerConnectionId: 'pc-1',
      transceiverId: 'sender-1:TR_shared',
    );

    expect(receiver.track, isNull);
    expect(receiver.transceiverId, 'sender-1:TR_shared');
  });

  test('passes distinct rtpTransceiverId for receivers sharing one receiverId',
      () async {
    final calls = <Map<dynamic, dynamic>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'frameCryptorFactoryCreateFrameCryptor') {
        calls.add(Map<dynamic, dynamic>.from(call.arguments as Map));
        return <String, dynamic>{'frameCryptorId': 'fc-${calls.length}'};
      }
      return null;
    });

    final first = RTCRtpTransceiverNative.fromMap(
      transceiverMap('sender-1:TR_shared'),
      peerConnectionId: 'pc-1',
    );
    final second = RTCRtpTransceiverNative.fromMap(
      transceiverMap('sender-2:TR_shared'),
      peerConnectionId: 'pc-1',
    );
    final keyProvider = KeyProviderImpl('kp-1');

    final secondCryptor =
        await FrameCryptorFactoryImpl.instance.createFrameCryptorForRtpReceiver(
      participantId: 'p1',
      receiver: second.receiver,
      algorithm: Algorithm.kAesGcm,
      keyProvider: keyProvider,
    );
    addTearDown(() async {
      // Cancel the event channel subscription without invoking native dispose.
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
              'FlutterWebRTC/frameCryptorEventfc-1', null, (_) {});
    });
    expect(secondCryptor.participantId, 'p1');

    await FrameCryptorFactoryImpl.instance.createFrameCryptorForRtpReceiver(
      participantId: 'p1',
      receiver: first.receiver,
      algorithm: Algorithm.kAesGcm,
      keyProvider: keyProvider,
    );

    expect(calls, hasLength(2));
    expect(calls[0]['rtpReceiverId'], 'TR_shared');
    expect(calls[0]['rtpTransceiverId'], 'sender-2:TR_shared');
    expect(calls[1]['rtpReceiverId'], 'TR_shared');
    expect(calls[1]['rtpTransceiverId'], 'sender-1:TR_shared');
  });

  test('passes null rtpTransceiverId on legacy receiver without transceiver',
      () async {
    final calls = <Map<dynamic, dynamic>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'frameCryptorFactoryCreateFrameCryptor') {
        calls.add(Map<dynamic, dynamic>.from(call.arguments as Map));
        return <String, dynamic>{'frameCryptorId': 'fc-legacy'};
      }
      return null;
    });

    final legacyReceiver = RTCRtpReceiverNative.fromMap(
      receiverMap(),
      peerConnectionId: 'pc-1',
    );

    await FrameCryptorFactoryImpl.instance.createFrameCryptorForRtpReceiver(
      participantId: 'p1',
      receiver: legacyReceiver,
      algorithm: Algorithm.kAesGcm,
      keyProvider: KeyProviderImpl('kp-1'),
    );

    expect(calls, hasLength(1));
    expect(calls[0]['rtpReceiverId'], 'TR_shared');
    expect(calls[0]['rtpTransceiverId'], isNull);
  });
}

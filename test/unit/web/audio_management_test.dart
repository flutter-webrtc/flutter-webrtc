@TestOn('browser')
library;

import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_webrtc/flutter_webrtc.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('FlutterWebRTC.Method');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('speakerphone and audio session methods do nothing', () async {
    await Helper.setSpeakerphoneOn(true);
    await Helper.setSpeakerphoneOnButPreferBluetooth();
    await Helper.ensureAudioSession();

    expect(calls, isEmpty);
  });

  test('selectAudioInput points to getUserMedia', () async {
    await expectLater(
      Helper.selectAudioInput('mic-1'),
      throwsA(isA<UnsupportedError>().having((e) => e.message, 'message',
          allOf(contains('getUserMedia'), contains('deviceId')))),
    );

    expect(calls, isEmpty);
  });
}

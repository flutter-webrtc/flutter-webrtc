import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_webrtc/flutter_webrtc.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('FlutterWebRTC.Method');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'initialize') calls.add(call);
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('native platforms receive the audio management calls', () async {
    await Helper.selectAudioInput('mic-1');
    await Helper.setSpeakerphoneOn(true);
    await Helper.ensureAudioSession();
    await Helper.setSpeakerphoneOnButPreferBluetooth();

    expect(calls, [
      isMethodCall('selectAudioInput', arguments: {'deviceId': 'mic-1'}),
      isMethodCall('enableSpeakerphone', arguments: {'enable': true}),
      isMethodCall('ensureAudioSession', arguments: null),
      isMethodCall('enableSpeakerphoneButPreferBluetooth', arguments: null),
    ]);
  });
}

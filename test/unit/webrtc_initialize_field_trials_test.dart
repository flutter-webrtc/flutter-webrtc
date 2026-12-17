import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_webrtc/src/native/utils.dart';

/// Covers the `fieldTrials` option of WebRTC.initialize(): it is checked and
/// normalized on the Dart side, and leaving it out changes nothing in what is
/// sent to the native plugin.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final methodChannel = MethodChannel('FlutterWebRTC.Method');
  final calls = <MethodCall>[];
  final printed = <String?>[];
  final originalDebugPrint = debugPrint;

  setUp(() {
    calls.clear();
    printed.clear();
    WebRTC.initialized = false;
    methodChannel.setMockMethodCallHandler((MethodCall methodCall) async {
      calls.add(methodCall);
      return null;
    });
    debugPrint = (String? message, {int? wrapWidth}) => printed.add(message);
  });

  tearDown(() {
    methodChannel.setMockMethodCallHandler(null);
    WebRTC.initialized = false;
    debugPrint = originalDebugPrint;
  });

  Map<dynamic, dynamic> sentOptions() =>
      (calls.single.arguments as Map)['options'] as Map;

  Future<Object?> sentTrials(Object? fieldTrials) async {
    calls.clear();
    WebRTC.initialized = false;
    await WebRTC.initialize(options: {'fieldTrials': fieldTrials});
    return sentOptions()['fieldTrials'];
  }

  test('sends the options unchanged when fieldTrials is absent', () async {
    await WebRTC.initialize(options: {'enableWARP': true});
    expect(calls.single.method, 'initialize');
    expect(sentOptions(), {'enableWARP': true});
  });

  test('passes a canonical fieldTrials string to the platform', () async {
    await WebRTC.initialize(options: {
      'zeroPlayoutDelay': true,
      'fieldTrials': 'WebRTC-Audio-NetEqDelayManagerConfig/quantile:0.9',
    });
    expect(sentOptions(), {
      'zeroPlayoutDelay': true,
      'fieldTrials': 'WebRTC-Audio-NetEqDelayManagerConfig/quantile:0.9/',
    });
    expect(await sentTrials('A/Enabled/B/x:1,y:false'),
        'A/Enabled/B/x:1,y:false/');
  });

  test('keeps a trial repeated with the same value once', () async {
    expect(await sentTrials('A/1/B/2/A/1/'), 'A/1/B/2/');
  });

  test('drops an empty or null fieldTrials option', () async {
    await WebRTC.initialize(options: {'fieldTrials': ''});
    expect(sentOptions(), isEmpty);
    calls.clear();
    WebRTC.initialized = false;
    await WebRTC.initialize(options: {'fieldTrials': null});
    expect(sentOptions(), isEmpty);
  });

  test('throws on malformed strings without initializing', () async {
    for (final bad in <Object>[
      'A',
      'A/',
      'A/1/B',
      '/1/',
      'A//',
      'A/1//2/',
      42,
    ]) {
      await expectLater(
          WebRTC.initialize(options: {'fieldTrials': bad}), throwsArgumentError,
          reason: '$bad');
    }
    expect(calls, isEmpty);
    expect(WebRTC.initialized, isFalse);
  });

  test('throws when a trial is given two different values', () async {
    await expectLater(
        WebRTC.initialize(options: {'fieldTrials': 'A/1/B/2/A/3/'}),
        throwsArgumentError);
    expect(calls, isEmpty);
    expect(WebRTC.initialized, isFalse);
  });

  test('stays uninitialized when the platform rejects the trials', () async {
    methodChannel.setMockMethodCallHandler((MethodCall methodCall) async {
      throw PlatformException(code: 'initialize', message: 'clash');
    });
    await expectLater(
        WebRTC.initialize(
            options: {'enableWARP': true, 'fieldTrials': 'X/Disabled/'}),
        throwsA(isA<PlatformException>()));
    expect(WebRTC.initialized, isFalse);
  });

  test('logs and ignores fieldTrials once already initialized', () async {
    await WebRTC.initialize();
    calls.clear();
    await WebRTC.initialize(options: {'fieldTrials': 'A/1/'});
    expect(calls, isEmpty);
    expect(printed.single, contains('already initialized'));
  });

  test('does not log for later calls without fieldTrials', () async {
    await WebRTC.initialize();
    await WebRTC.initialize(options: {'logSeverity': 'none'});
    expect(printed, isEmpty);
  });

  test('does not modify the caller\'s map', () async {
    final options = <String, dynamic>{'fieldTrials': 'A/1'};
    await WebRTC.initialize(options: options);
    expect(options, {'fieldTrials': 'A/1'});
  });
}

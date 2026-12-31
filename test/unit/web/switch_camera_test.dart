@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

import 'package:flutter_webrtc/flutter_webrtc.dart';

void main() {
  final mediaDevices = web.window.navigator.mediaDevices as JSObject;
  final requests = <Object?>[];
  final applied = <Object?>[];
  late web.MediaStream camera;
  late bool rejectConstraints;

  void openCameraWith(Map<String, Object?> constraints) {
    mediaDevices['getUserMedia'] = ((JSAny? request) {
      requests.add(request.dartify());
      final canvas = web.HTMLCanvasElement()..getContext('2d');
      camera = canvas.captureStream();
      (camera.getVideoTracks().toDart.single as JSObject)
        ..['getConstraints'] = (() => constraints.jsify()).toJS
        ..['applyConstraints'] = ((JSAny? constraints) {
          applied.add(constraints.dartify());
          return (rejectConstraints
                  ? Future<JSAny?>.error('OverconstrainedError')
                  : Future<JSAny?>.value())
              .toJS;
        }).toJS;
      return Future.value(camera).toJS;
    }).toJS;
  }

  setUp(() {
    applied.clear();
    rejectConstraints = false;
    final back = {
      'kind': 'videoinput',
      'deviceId': 'back',
      'groupId': 'back-group',
      'label': 'back camera',
    }.jsify();
    mediaDevices['enumerateDevices'] =
        (() => Future.value([back].toJS).toJS).toJS;
  });

  tearDown(() {
    mediaDevices.delete('getUserMedia'.toJS);
    mediaDevices.delete('enumerateDevices'.toJS);
  });

  Future<MediaStream> openFrontCamera() async {
    openCameraWith({
      'width': {'exact': 1280},
      'frameRate': 15,
      'zoom': true,
      'advanced': [
        {'zoom': 2},
        {'frameRate': 10},
      ],
      'deviceId': 'front',
      'groupId': 'front-group',
      'facingMode': {'exact': 'user'},
    });
    final stream = await navigator.mediaDevices.getUserMedia({'video': true});
    openCameraWith({'deviceId': 'back'});
    requests.clear();
    return stream;
  }

  test('switchCamera keeps the constraints of the old track', () async {
    final stream = await openFrontCamera();
    final frontCamera = camera;
    final microphone = web.AudioContext().createMediaStreamDestination().stream;
    frontCamera.addTrack(microphone.getAudioTracks().toDart.single);
    final oldTrack = frontCamera.getVideoTracks().toDart.single;

    expect(
        await Helper.switchCamera(
            stream.getVideoTracks().single, 'back', stream),
        isTrue);

    expect(requests, [
      {
        'audio': false,
        'video': {'deviceId': 'back'},
      }
    ]);
    expect(applied, [
      {
        'width': {'exact': 1280},
        'frameRate': 15,
        'advanced': [
          {},
          {'frameRate': 10},
        ],
        'deviceId': 'back',
      }
    ]);
    expect(oldTrack.readyState, 'ended');
    expect(stream.getVideoTracks().single.id,
        camera.getVideoTracks().toDart.single.id);
    expect(stream.getAudioTracks().single.id,
        microphone.getAudioTracks().toDart.single.id);
  });

  test('switchCamera succeeds when the new camera rejects the constraints',
      () async {
    rejectConstraints = true;
    final stream = await openFrontCamera();

    expect(
        await Helper.switchCamera(
            stream.getVideoTracks().single, 'back', stream),
        isTrue);

    expect(applied, hasLength(1));
    expect(stream.getVideoTracks().single.id,
        camera.getVideoTracks().toDart.single.id);
  });
}

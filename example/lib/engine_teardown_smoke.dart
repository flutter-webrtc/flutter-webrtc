// Native regression check: run with the Windows or Linux example runner.
// See Documentation/desktop-engine-teardown.md for instructions.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

// `screen` (default), `camera` or `none`.
const _videoSource = String.fromEnvironment(
  'TEARDOWN_VIDEO',
  defaultValue: 'screen',
);

// Quits the app while remote video renders and remote data channels keep
// arriving, so the plugin is destroyed with all of them still alive. Dart
// cannot report anything after that: success is a zero process exit code.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final watchdog = Timer(const Duration(seconds: 60), () {
    stderr.writeln('FAIL: the call did not start in time');
    exit(1);
  });

  try {
    if (!Platform.isLinux && !Platform.isWindows) {
      throw StateError('This regression check requires Linux or Windows');
    }
    final localRenderer = RTCVideoRenderer();
    final remoteRenderer = RTCVideoRenderer();
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    runApp(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            Expanded(child: RTCVideoView(localRenderer)),
            Expanded(child: RTCVideoView(remoteRenderer)),
          ],
        ),
      ),
    );

    final offerer = await createPeerConnection({});
    final answerer = await createPeerConnection({});
    offerer.onIceCandidate = answerer.addCandidate;
    answerer.onIceCandidate = offerer.addCandidate;

    final stream = await _openVideo();
    if (stream != null) {
      localRenderer.srcObject = stream;
      for (final track in stream.getVideoTracks()) {
        await offerer.addTrack(track, stream);
      }
    }
    final remoteVideo = Completer<void>();
    answerer.onTrack = (event) {
      if (event.track.kind == 'video' && event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams.first;
        remoteRenderer.onFirstFrameRendered = () {
          if (!remoteVideo.isCompleted) remoteVideo.complete();
        };
      }
    };
    var receivedChannels = 0;
    answerer.onDataChannel = (channel) {
      receivedChannels++;
      channel.onMessage = (_) {};
    };

    // Negotiates SCTP, so later channels open without renegotiation.
    final firstChannel = await offerer.createDataChannel(
      'first',
      RTCDataChannelInit(),
    );
    final firstChannelOpen = Completer<void>();
    firstChannel.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelOpen &&
          !firstChannelOpen.isCompleted) {
        firstChannelOpen.complete();
      }
    };

    final offer = await offerer.createOffer();
    await offerer.setLocalDescription(offer);
    await answerer.setRemoteDescription(offer);
    final answer = await answerer.createAnswer();
    await answerer.setLocalDescription(answer);
    await offerer.setRemoteDescription(answer);

    await firstChannelOpen.future.timeout(const Duration(seconds: 20));
    if (stream != null) {
      await remoteVideo.future.timeout(const Duration(seconds: 20));
    }
    watchdog.cancel();

    // Each new channel reaches the answerer through OnDataChannel on the
    // signaling thread. Keep creating them until the process is gone.
    var createdChannels = 0;
    Timer.periodic(const Duration(milliseconds: 1), (_) async {
      final channel = await offerer.createDataChannel(
        'flood${createdChannels++}',
        RTCDataChannelInit(),
      );
      channel.onDataChannelState = (state) {
        if (state == RTCDataChannelState.RTCDataChannelOpen) {
          unawaited(channel.send(RTCDataChannelMessage('x' * 64)));
        }
      };
    });
    await Future<void>.delayed(const Duration(milliseconds: 500));

    stdout.writeln(
      'Quitting with video: ${stream != null ? _videoSource : 'none'}, '
      '$createdChannels channels created, $receivedChannels received',
    );
    if (Platform.isWindows) {
      _closeRunnerWindow();
    } else {
      await ServicesBinding.instance.exitApplication(AppExitType.required);
    }
  } catch (error, stackTrace) {
    stderr.writeln('FAIL: $error\n$stackTrace');
    watchdog.cancel();
    exit(1);
  }
}

Future<MediaStream?> _openVideo() async {
  switch (_videoSource) {
    case 'camera':
      return navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': true,
      });
    case 'screen':
      final sources = await desktopCapturer.getSources(
        types: [SourceType.Screen],
      );
      if (sources.isEmpty) {
        throw StateError('No screen to capture; use TEARDOWN_VIDEO=none');
      }
      return navigator.mediaDevices.getDisplayMedia({
        'video': {
          'deviceId': {'exact': sources.first.id},
          'mandatory': {'frameRate': 30.0},
        },
      });
    case 'none':
      return null;
    default:
      throw ArgumentError.value(_videoSource, 'TEARDOWN_VIDEO');
  }
}

// On Windows, AppExitType.required makes the runner post WM_QUIT, and the
// runner template then crashes while it destroys the view, also without this
// plugin. WM_CLOSE takes the same path as the window's close button.
void _closeRunnerWindow() {
  _enumWindows(Pointer.fromFunction<_EnumWindowsProc>(_findRunnerWindow, 1), 0);
  if (_runnerWindow == 0) {
    throw StateError('The runner window was not found');
  }
  _postMessage(_runnerWindow, _wmClose, 0, 0);
}

typedef _EnumWindowsProc = Int32 Function(IntPtr hwnd, IntPtr lParam);

const _wmClose = 0x0010;
const _gwOwner = 4;
var _runnerWindow = 0;

final _user32 = DynamicLibrary.open('user32.dll');
final _enumWindows = _user32.lookupFunction<
    Int32 Function(Pointer<NativeFunction<_EnumWindowsProc>>, IntPtr),
    int Function(Pointer<NativeFunction<_EnumWindowsProc>>, int)>(
  'EnumWindows',
);
final _getWindowThreadProcessId = _user32.lookupFunction<
    Uint32 Function(IntPtr, Pointer<Uint32>),
    int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
final _isWindowVisible =
    _user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
  'IsWindowVisible',
);
final _getWindow = _user32
    .lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>(
  'GetWindow',
);
final _postMessage = _user32.lookupFunction<
    Int32 Function(IntPtr, Uint32, IntPtr, IntPtr),
    int Function(int, int, int, int)>('PostMessageW');

// The visible top-level window of this process without an owner.
int _findRunnerWindow(int hwnd, int lParam) {
  final processId = calloc<Uint32>();
  try {
    _getWindowThreadProcessId(hwnd, processId);
    if (processId.value == pid &&
        _isWindowVisible(hwnd) != 0 &&
        _getWindow(hwnd, _gwOwner) == 0) {
      _runnerWindow = hwnd;
      return 0;
    }
    return 1;
  } finally {
    calloc.free(processId);
  }
}

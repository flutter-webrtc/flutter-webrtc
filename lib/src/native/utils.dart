import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../native_logs_listener.dart';

class WebRTC {
  static const MethodChannel _channel = MethodChannel('FlutterWebRTC.Method');

  static bool get platformIsDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  static bool get platformIsWindows => Platform.isWindows;

  static bool get platformIsMacOS => Platform.isMacOS;

  static bool get platformIsLinux => Platform.isLinux;

  static bool get platformIsMobile => Platform.isIOS || Platform.isAndroid;

  static bool get platformIsIOS => Platform.isIOS;

  static bool get platformIsAndroid => Platform.isAndroid;

  static bool get platformIsWeb => false;

  static Future<T?> invokeMethod<T, P>(String methodName,
      [dynamic param]) async {
    await initialize(options: {
      'logSeverity': NativeLogsListener.instance.severity,
    });

    return _channel.invokeMethod<T>(
      methodName,
      param,
    );
  }

  static bool initialized = false;

  /// Initialize the WebRTC plugin. If this is not manually called, will be
  /// initialized with default settings.
  ///
  /// Params:
  ///
  /// "networkIgnoreMask": a list of AdapterType objects converted to string with `.value`
  ///
  /// Android specific params:
  ///
  /// "forceSWCodec": a boolean that forces software codecs to be used for video.
  ///
  /// "forceSWCodecList": a list of strings of software codecs that should use software.
  ///
  /// "androidAudioConfiguration": an AndroidAudioConfiguration object mapped with toMap()
  ///
  /// "bypassVoiceProcessing": a boolean that bypasses the audio processing for the audio device.
  ///
  /// "androidUseHardwareAudioProcessing": (Android only) defaults to true. Set to false to leave
  ///                    the platform hardware AEC/NS off and let the WebRTC software APM handle
  ///                    echo/noise instead (useful when a device's built-in AEC is unreliable).
  ///
  /// "audioSampleRate": (Android only) Sets both input and output sample rate in Hz (e.g., 48000).
  ///                    If not specified, uses the native device's default sample rate.
  ///
  /// "audioOutputSampleRate": (Android only) Sets only output sample rate in Hz (e.g., 48000).
  ///                          Takes precedence over audioSampleRate for output.
  ///                          If not specified, uses audioSampleRate or native default.
  ///
  /// "enableWARP": (Android/iOS/macOS/Windows/Linux) a boolean that opts into WARP
  ///               (WebRTC Abridged Roundtrip Protocol, draft-uberti-tsvwg-warp),
  ///               which shortens the ~6 RTT WebRTC setup down to ~2 RTT. It
  ///               piggybacks the DTLS handshake on the ICE STUN binding exchange
  ///               (the `WebRTC-IceHandshakeDtls` field trial) so the DTLS and ICE
  ///               negotiations run in parallel instead of one after the other,
  ///               and turns on DSCP marking (`enableDscp`) for every peer
  ///               connection. Field trials are process global and are read when a
  ///               peer connection builds its transports, which is why this lives
  ///               here and not in the peer connection configuration: it has to be
  ///               set before the first peer connection is created.
  ///               See https://www.ietf.org/archive/id/draft-uberti-tsvwg-warp-00.html
  ///
  /// "zeroPlayoutDelay": (Android/iOS/macOS/Windows/Linux) a boolean that plays out every
  ///                     received frame as soon as it is decoded instead of
  ///                     holding it back for the jitter buffer target delay (the
  ///                     `WebRTC-ForcePlayoutDelay/min_ms:0,max_ms:0/` field
  ///                     trial, which pins the playout delay to 0 ms). Trades the
  ///                     jitter buffer's smoothing for latency, so it is meant
  ///                     for low latency scenarios on reliable networks. Like
  ///                     `enableWARP` it is a field trial, so it has to be set
  ///                     before the first peer connection is created.
  ///
  /// "enableFlexFec": (Android/iOS/macOS/Windows/Linux) a boolean that lets video
  ///                  senders negotiate FlexFEC (flexfec-03) forward error
  ///                  correction (the `WebRTC-FlexFEC-03` and
  ///                  `WebRTC-FlexFEC-03-Advertised` field trials). Receiving
  ///                  FlexFEC needs no option. Per sender protection is set with
  ///                  `Helper.setFecProtection`. Simulcast senders should not
  ///                  offer flexfec-03: remove it from their codec preferences.
  ///                  Like `enableWARP` it is a field trial, so it has to be set
  ///                  before the first peer connection is created.
  ///
  /// "fieldTrials": (Android/Windows/Linux) a string of extra WebRTC field
  ///                trials in libwebrtc's `Name1/Value1/Name2/Value2/` form,
  ///                for example
  ///                `WebRTC-Audio-NetEqDelayManagerConfig/quantile:0.9/`.
  ///                The trailing `/` may be left out. Field trials are process
  ///                global and only read when the peer connection factory is
  ///                created, so this has to be passed to the first
  ///                [initialize] call, before any other plugin call (which
  ///                initializes with defaults), and a change only applies
  ///                after the app restarts. A later call is ignored, with a
  ///                debug log. The trials are added to the ones the options
  ///                above turn on. A name given twice with the same value is
  ///                kept once; a name given two different values, here or by
  ///                one of the options above, makes [initialize] fail, as
  ///                does a malformed string ([ArgumentError] for problems
  ///                found in Dart, [PlatformException] for a clash with the
  ///                options above). An empty string is the same as leaving the
  ///                option out. Ignored, with a debug log, on iOS and macOS.
  ///                Field trials are not a stable API: names and values change
  ///                between libwebrtc releases.
  static Future<void> initialize({Map<String, dynamic>? options}) async {
    if (initialized) {
      final trials = options?[_fieldTrialsKey];
      if (trials is String && trials.isNotEmpty) {
        debugPrint('flutter_webrtc: WebRTC is already initialized, the '
            '"fieldTrials" initialize() option is ignored.');
      }
      return;
    }
    var opts = options ?? <String, dynamic>{};
    if (opts.containsKey(_fieldTrialsKey)) {
      opts = Map<String, dynamic>.of(opts);
      final trials = _normalizeFieldTrials(opts.remove(_fieldTrialsKey));
      if (trials.isNotEmpty) {
        if (Platform.isIOS || Platform.isMacOS) {
          debugPrint('flutter_webrtc: the "fieldTrials" initialize() option '
              'is not supported on this platform and is ignored.');
        } else {
          opts[_fieldTrialsKey] = trials;
        }
      }
    }
    await _channel.invokeMethod<void>('initialize', <String, dynamic>{
      'options': opts,
    });
    initialized = true;
  }

  static const _fieldTrialsKey = 'fieldTrials';

  /// Checks a `fieldTrials` initialize() option and returns it in the
  /// canonical `Name1/Value1/Name2/Value2/` form, with exact repeats removed,
  /// or an empty string when [value] is null or empty. Throws an
  /// [ArgumentError] if [value] is not a string, is not a list of non-empty
  /// `Name/Value` pairs, or gives one name two different values.
  static String _normalizeFieldTrials(Object? value) {
    if (value == null) return '';
    if (value is! String) {
      throw ArgumentError.value(
          value, _fieldTrialsKey, 'must be a String of Name/Value/ pairs');
    }
    if (value.isEmpty) return '';
    final trials = value.endsWith('/') ? value : '$value/';
    final parts = trials.substring(0, trials.length - 1).split('/');
    if (parts.length.isOdd || parts.any((part) => part.isEmpty)) {
      throw ArgumentError.value(value, _fieldTrialsKey,
          'must be non-empty Name/Value pairs, like "Name1/Value1/Name2/Value2/"');
    }
    final values = <String, String>{};
    for (var i = 0; i < parts.length; i += 2) {
      final previous = values.putIfAbsent(parts[i], () => parts[i + 1]);
      if (previous != parts[i + 1]) {
        throw ArgumentError.value(value, _fieldTrialsKey,
            'gives ${parts[i]} two values, $previous and ${parts[i + 1]}');
      }
    }
    return values.entries.map((e) => '${e.key}/${e.value}/').join();
  }
}

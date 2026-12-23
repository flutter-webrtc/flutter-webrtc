import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_webrtc/src/native/media_stream_track_impl.dart';

void main() {
  MediaStreamTrackNative track(String id, [String owner = 'local']) =>
      MediaStreamTrackNative(id, id, 'video', true, owner);

  test('a camera another app took mutes the local track, and unmutes it back',
      () {
    final t = track('cam-1');
    final calls = <String>[];
    t.onMute = () => calls.add('mute');
    t.onUnMute = () => calls.add('unmute');

    MediaStreamTrackNative.sourceMuteChanged('cam-1', true);
    expect(t.muted, isTrue);
    MediaStreamTrackNative.sourceMuteChanged('cam-1', true);
    MediaStreamTrackNative.sourceMuteChanged('cam-1', false);

    expect(t.muted, isFalse);
    expect(calls, ['mute', 'unmute']);
  });

  test('every object of the same local track is told', () {
    final a = track('cam-2');
    final b = track('cam-2');
    MediaStreamTrackNative.sourceMuteChanged('cam-2', true);
    expect([a.muted, b.muted], [true, true]);
  });

  test('remote tracks and other ids are not touched', () {
    final remote = track('cam-3', 'pc-1');
    final other = track('cam-4');
    MediaStreamTrackNative.sourceMuteChanged('cam-3', true);
    expect([remote.muted, other.muted], [false, false]);
  });
}

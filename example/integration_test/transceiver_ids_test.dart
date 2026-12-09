import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:integration_test/integration_test.dart';

Future<RTCPeerConnection> _pc() async {
  final pc = await createPeerConnection({'sdpSemantics': 'unified-plan'});
  addTearDown(() async {
    await pc.close();
    await pc.dispose();
  });
  return pc;
}

Future<RTCRtpTransceiver> _add(RTCPeerConnection pc, RTCRtpMediaType kind) =>
    pc.addTransceiver(
      kind: kind,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendOnly),
    );

/// The codec names of the first m=video section, in payload order.
List<String> _videoCodecs(String sdp) {
  final lines = sdp.split('\r\n');
  final m = lines.indexWhere((l) => l.startsWith('m=video'));
  final section = lines.skip(m + 1).takeWhile((l) => !l.startsWith('m='));
  String name(String pt) => section
      .firstWhere((l) => l.startsWith('a=rtpmap:$pt '))
      .split(' ')[1]
      .split('/')[0];
  return lines[m].split(' ').skip(3).map(name).toList();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('codec preferences reach their own transceiver before any offer',
      () async {
    final pc = await _pc();
    await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeAudio);
    final video = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeVideo);

    // a media codec the offer does not list first, whichever the build has
    const auxiliary = {'rtx', 'red', 'ulpfec', 'flexfec-03'};
    final target = _videoCodecs((await pc.createOffer()).sdp!)
        .skip(1)
        .firstWhere((c) => !auxiliary.contains(c.toLowerCase()));
    bool isTarget(RTCRtpCodecCapability c) =>
        c.mimeType.toLowerCase() == 'video/${target.toLowerCase()}';
    final codecs = (await getRtpSenderCapabilities('video')).codecs!;
    await video.setCodecPreferences(
        [...codecs.where(isTarget), ...codecs.where((c) => !isTarget(c))]);

    expect(_videoCodecs((await pc.createOffer()).sdp!).first, target);
  });

  test('a transceiver is still found once setLocalDescription gave it a mid',
      () async {
    final pc = await _pc();
    await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeAudio);
    final video = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeVideo);
    await pc.setLocalDescription(await pc.createOffer());

    await video.setDirection(TransceiverDirection.Inactive);

    final same = (await pc.getTransceivers())
        .where((t) => t.sender.senderId == video.sender.senderId)
        .single;
    expect(same.mid, isNotEmpty);
    expect(await same.getDirection(), TransceiverDirection.Inactive);
    expect(await video.getDirection(), TransceiverDirection.Inactive);
  });

  test('stop reaches its own transceiver before any offer', () async {
    final pc = await _pc();
    final audio = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeAudio);
    final video = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeVideo);

    await video.stop();

    expect(await audio.getDirection(), TransceiverDirection.SendOnly);
    expect(await video.getDirection(), TransceiverDirection.Stopped);
  });

  test('an object keeps its id once setLocalDescription gave it a mid',
      () async {
    final pc = await _pc();
    await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeAudio);
    final video = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeVideo);
    await pc.setLocalDescription(await pc.createOffer());

    final same = (await pc.getTransceivers())
        .where((t) => t.sender.senderId == video.sender.senderId)
        .single;
    expect(same.mid, isNotEmpty);
    expect(same.transceiverId, video.transceiverId);
  });

  test('the object addTransceiver returned works after getTransceivers',
      () async {
    final pc = await _pc();
    await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeAudio);
    final video = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeVideo);
    await pc.getTransceivers();

    await video.setDirection(TransceiverDirection.Inactive);

    expect(await video.getDirection(), TransceiverDirection.Inactive);
  });

  test('a transceiver from onTrack is found by its id', () async {
    final sender = await _pc();
    final receiver = await _pc();
    await _add(sender, RTCRtpMediaType.RTCRtpMediaTypeVideo);
    final tracked = Completer<RTCTrackEvent>();
    receiver.onTrack = (event) {
      if (!tracked.isCompleted) tracked.complete(event);
    };

    await receiver.setRemoteDescription(await sender.createOffer());
    final remote = (await tracked.future).transceiver!;

    expect((await receiver.getTransceivers()).map((t) => t.transceiverId),
        contains(remote.transceiverId));
    await remote.setDirection(TransceiverDirection.Inactive);
    expect(await remote.getDirection(), TransceiverDirection.Inactive);
  });

  test('ids stay the same across calls and differ between transceivers',
      () async {
    final pc = await _pc();
    final audio = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeAudio);
    final video = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeVideo);

    expect(audio.transceiverId, isNotEmpty);
    expect(video.transceiverId, isNot(audio.transceiverId));
    final again = await pc.getTransceivers();
    expect(again.map((t) => t.transceiverId),
        [audio.transceiverId, video.transceiverId]);
  });
}

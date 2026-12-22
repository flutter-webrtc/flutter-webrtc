import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_webrtc/src/native/rtc_rtp_sender_impl.dart';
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

Future<void> _negotiate(RTCPeerConnection a, RTCPeerConnection b) async {
  // The default offer requests audio and video, adding extra transceivers.
  final offer = await a.createOffer({});
  await a.setLocalDescription(offer);
  await b.setRemoteDescription(offer);
  final answer = await b.createAnswer({});
  await b.setLocalDescription(answer);
  await a.setRemoteDescription(answer);
}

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

  test('a negotiated mid still selects only its own transceiver', () async {
    final pc = await _pc();
    final audio = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeAudio);
    final video = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeVideo);
    await _negotiate(pc, await _pc());
    final negotiated = (await pc.getTransceivers())
        .singleWhere((t) => t.transceiverId == video.transceiverId);
    expect(negotiated.mid, isNotEmpty);
    expect(negotiated.mid, isNot(video.transceiverId));

    // The Dart API always sends the opaque id. Emulate a legacy caller.
    await WebRTC.invokeMethod('rtpTransceiverSetDirection', {
      'peerConnectionId': (video.sender as RTCRtpSenderNative).peerConnectionId,
      'transceiverId': negotiated.mid,
      'direction': 'inactive',
    });

    expect(await audio.getDirection(), TransceiverDirection.SendOnly);
    expect(await video.getDirection(), TransceiverDirection.Inactive);
  });

  test('stopping video after negotiation leaves audio untouched', () async {
    final pc = await _pc();
    final audio = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeAudio);
    final video = await _add(pc, RTCRtpMediaType.RTCRtpMediaTypeVideo);
    await _negotiate(pc, await _pc());

    await video.stop();

    expect(await audio.getDirection(), TransceiverDirection.SendOnly);
    expect(await video.getDirection(), TransceiverDirection.Stopped);
  });

  test('a retired handle cannot stop a replacement using the same track',
      () async {
    // Borrow a receiver track so the test needs no camera permission.
    final source =
        await _add(await _pc(), RTCRtpMediaType.RTCRtpMediaTypeVideo);
    final track = source.receiver.track!;
    if (WebRTC.platformIsAndroid) {
      // Android's addTransceiver only accepts tracks registered locally.
      final stream = await createLocalMediaStream('local');
      addTearDown(stream.dispose);
      await stream.addTrack(track);
      await WebRTC.invokeMethod(
          'mediaStreamGetTracks', {'streamId': stream.id});
    }

    final pc = await _pc();
    final peer = await _pc();
    final original = await pc.addTransceiver(track: track);
    await _negotiate(pc, peer);
    final retired = (await pc.getTransceivers()).single;
    final remote = (await peer.getTransceivers()).single;
    expect(retired.mid, isNotEmpty);

    await original.stop();
    await _negotiate(pc, peer);
    expect(await pc.getTransceivers(), isEmpty);

    final replacement = await pc.addTransceiver(track: track);
    expect(replacement.sender.senderId, retired.sender.senderId);
    await expectLater(retired.stop(),
        throwsA(startsWith('Unable to RTCRtpTransceiver::stop:')));
    expect(await replacement.getDirection(), TransceiverDirection.SendRecv);
    expect(replacement.transceiverId, isNot(retired.transceiverId));

    // On the receiving peer it is the receiver id that gets reused.
    await _negotiate(pc, peer);
    final remoteReplacement = (await peer.getTransceivers()).single;
    expect(remoteReplacement.receiver.receiverId, remote.receiver.receiverId);
    expect(remoteReplacement.transceiverId, isNot(remote.transceiverId));
    await expectLater(remote.stop(),
        throwsA(startsWith('Unable to RTCRtpTransceiver::stop:')));
    expect(
        await remoteReplacement.getDirection(), TransceiverDirection.RecvOnly);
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

  test('onTrack reports its own transceiver when receiver ids repeat',
      () async {
    final a = await _pc();
    final b = await _pc();
    final events = <RTCTrackEvent>[];
    b.onTrack = events.add;
    final first = await _add(a, RTCRtpMediaType.RTCRtpMediaTypeVideo);
    RTCRtpTransceiver? second;

    // Emulates a server that moves one track between two media sections. Both
    // sections use the same track id, and the one that sends nothing has none.
    Future<void> negotiate(int expectedEvents) async {
      final offer = await a.createOffer({});
      await a.setLocalDescription(offer);
      var sdp = offer.sdp!;
      if (second != null) {
        sdp = sdp.replaceAll(second.sender.senderId, first.sender.senderId);
      }
      sdp = sdp.split('\r\nm=').map((section) {
        if (!section.contains('\r\na=inactive')) return section;
        return section
            .split('\r\n')
            .where((l) => !l.startsWith('a=msid:') && !l.startsWith('a=ssrc'))
            .join('\r\n');
      }).join('\r\nm=');
      await b.setRemoteDescription(RTCSessionDescription(sdp, offer.type));
      final answer = await b.createAnswer({});
      await b.setLocalDescription(answer);
      await a.setRemoteDescription(answer);
      for (var i = 0; i < 100 && events.length < expectedEvents; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    await negotiate(1);
    await first.setDirection(TransceiverDirection.Inactive);
    second = await _add(a, RTCRtpMediaType.RTCRtpMediaTypeVideo);
    await negotiate(2);
    await second.setDirection(TransceiverDirection.Inactive);
    await first.setDirection(TransceiverDirection.SendOnly);
    await negotiate(3);

    final all = await b.getTransceivers();
    expect(all, hasLength(2));
    expect(all[1].receiver.receiverId, all[0].receiver.receiverId);
    expect(events.map((e) => e.transceiver!.transceiverId), [
      all[0].transceiverId,
      all[1].transceiverId,
      all[0].transceiverId,
    ]);
  });
}

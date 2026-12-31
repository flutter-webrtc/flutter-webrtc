import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:webrtc_interface/webrtc_interface.dart';

import 'package:flutter_webrtc/src/native/rtc_data_channel_impl.dart';
import 'package:flutter_webrtc/src/native/rtc_peerconnection_impl.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const peerConnectionId = 'pc-data-channel-state-test';
  const createdChannelId = 'dc-created';
  const receivedChannelId = 'dc-received';

  const connecting = RTCDataChannelState.RTCDataChannelConnecting;
  const open = RTCDataChannelState.RTCDataChannelOpen;
  const closing = RTCDataChannelState.RTCDataChannelClosing;
  const closed = RTCDataChannelState.RTCDataChannelClosed;

  final methodChannel = MethodChannel('FlutterWebRTC.Method');
  final eventChannels = [
    MethodChannel('FlutterWebRTC/peerConnectionEvent$peerConnectionId'),
    for (final flutterId in [createdChannelId, receivedChannelId])
      MethodChannel(
          'FlutterWebRTC/dataChannelEvent$peerConnectionId$flutterId'),
  ];

  late RTCPeerConnectionNative pc;
  var createdId = 1;
  var nativeCloses = 0;

  setUp(() {
    createdId = 1;
    nativeCloses = 0;
    methodChannel.setMockMethodCallHandler((MethodCall methodCall) async {
      if (methodCall.method == 'dataChannelClose') nativeCloses++;
      if (methodCall.method == 'createDataChannel') {
        return <String, dynamic>{
          'id': createdId,
          'flutterId': createdChannelId,
        };
      }
      return null;
    });
    for (final channel in eventChannels) {
      channel.setMockMethodCallHandler((MethodCall methodCall) async => null);
    }
    pc = RTCPeerConnectionNative(peerConnectionId, {});
  });

  tearDown(() async {
    await pc.dispose();
    methodChannel.setMockMethodCallHandler(null);
    for (final channel in eventChannels) {
      channel.setMockMethodCallHandler(null);
    }
  });

  Future<RTCDataChannelNative> createChannel() async =>
      await pc.createDataChannel('data', RTCDataChannelInit())
          as RTCDataChannelNative;

  void sendState(RTCDataChannelNative dataChannel, String state, {int id = 1}) {
    dataChannel.eventListener(<dynamic, dynamic>{
      'event': 'dataChannelStateChanged',
      'id': id,
      'state': state,
    });
  }

  void sendMessage(RTCDataChannelNative dataChannel, String text) {
    dataChannel.eventListener(<dynamic, dynamic>{
      'event': 'dataChannelReceiveMessage',
      'id': 1,
      'type': 'text',
      'data': text,
    });
  }

  (List<Object>, List<Object>) record(RTCDataChannelNative dataChannel) {
    final callbacks = <Object>[];
    final streams = <Object>[];
    dataChannel.onDataChannelState = callbacks.add;
    dataChannel.onMessage = (message) => callbacks.add(message.text);
    dataChannel.stateChangeStream.listen(streams.add);
    dataChannel.messageStream.listen((message) => streams.add(message.text));
    return (callbacks, streams);
  }

  test('a created data channel starts out connecting', () async {
    final dataChannel = await createChannel();

    expect(dataChannel.state, connecting);
  });

  test('a repeated open is reported once', () async {
    final dataChannel = await createChannel();
    final (callbacks, streams) = record(dataChannel);

    sendState(dataChannel, 'open');
    sendState(dataChannel, 'open');

    expect(callbacks, [open]);
    expect(streams, [open]);
    expect(dataChannel.state, open);
  });

  test('an open that arrives after closing is ignored', () async {
    final dataChannel = await createChannel();
    final (callbacks, streams) = record(dataChannel);

    sendState(dataChannel, 'closing');
    sendState(dataChannel, 'open');
    expect(dataChannel.state, closing);
    sendState(dataChannel, 'closed');

    expect(callbacks, [closing, closed]);
    expect(streams, [closing, closed]);
    expect(dataChannel.state, closed);
  });

  test('connecting is not reported', () async {
    final dataChannel = await createChannel();
    final (callbacks, streams) = record(dataChannel);

    sendState(dataChannel, 'connecting');

    expect(callbacks, isEmpty);
    expect(streams, isEmpty);
    expect(dataChannel.state, connecting);
  });

  test('open is reported before a message that overtook it', () async {
    final dataChannel = await createChannel();
    final (callbacks, streams) = record(dataChannel);

    sendMessage(dataChannel, 'first');
    sendState(dataChannel, 'open');

    expect(callbacks, [open, 'first']);
    expect(streams, [open, 'first']);
    expect(dataChannel.state, open);
  });

  test('closing the channel from the open callback drops the message',
      () async {
    final dataChannel = await createChannel();
    final (callbacks, streams) = record(dataChannel);
    dataChannel.onDataChannelState = (state) {
      callbacks.add(state);
      if (state == open) dataChannel.close();
    };

    sendMessage(dataChannel, 'first');

    expect(callbacks, [open, closed]);
    expect(streams, [closed]);
    expect(dataChannel.state, closed);
  });

  test('a received data channel stays open and reports open once', () async {
    late RTCDataChannelNative dataChannel;
    late RTCDataChannelState? initialState;
    pc.onDataChannel = (channel) {
      dataChannel = channel as RTCDataChannelNative;
      initialState = channel.state;
    };
    pc.eventListener(<dynamic, dynamic>{
      'event': 'didOpenDataChannel',
      'id': 1,
      'label': 'remote',
      'flutterId': receivedChannelId,
    });
    final (callbacks, streams) = record(dataChannel);

    expect(initialState, open);
    sendState(dataChannel, 'connecting');
    expect(dataChannel.state, open);
    sendState(dataChannel, 'open');

    expect(callbacks, [open]);
    expect(streams, [open]);
    expect(dataChannel.state, open);
  });

  test('a late state without an id keeps the assigned id', () async {
    createdId = -1;
    final dataChannel = await createChannel();
    final (callbacks, _) = record(dataChannel);

    sendState(dataChannel, 'open', id: 5);
    sendState(dataChannel, 'connecting', id: -1);

    expect(dataChannel.id, 5);
    expect(callbacks, [open]);
  });

  test('an ignored state still delivers the assigned id', () async {
    createdId = -1;
    final dataChannel = await createChannel();
    final (callbacks, _) = record(dataChannel);

    sendState(dataChannel, 'open', id: -1);
    sendState(dataChannel, 'open', id: 5);

    expect(dataChannel.id, 5);
    expect(callbacks, [open]);
  });

  test('native closed followed by disposal reports closed only once', () async {
    final channel = await createChannel();
    final (callbacks, streams) = record(channel);
    sendState(channel, 'open');
    sendState(channel, 'closed');
    sendMessage(channel, 'late');
    await expectLater(
        channel.send(RTCDataChannelMessage('late')), throwsException);
    await channel.close();
    expect(callbacks, [open, closed]);
    expect(streams, [open, closed]);
    expect(nativeCloses, 1);
  });

  for (final firstMessage in [false, true]) {
    test('stream listener closes on open (message first = $firstMessage)',
        () async {
      final channel = await createChannel();
      Future<void>? closingFuture;
      channel.stateChangeStream.listen((state) {
        if (state == open) closingFuture = channel.close();
      });
      final (callbacks, streams) = record(channel);
      if (firstMessage) {
        sendMessage(channel, 'first');
      } else {
        sendState(channel, 'open');
      }
      expect(closingFuture, isNotNull);
      await closingFuture;
      expect(callbacks, [open, closed]);
      expect(streams, [open, closed]);
      expect(nativeCloses, 1);
    });
  }

  test('closing from a native closed callback still delivers closed', () async {
    final channel = await createChannel();
    final (_, streams) = record(channel);
    var calls = 0;
    channel.onDataChannelState = (_) {
      calls++;
      channel.close();
    };
    sendState(channel, 'closed');
    await channel.close();
    expect(calls, 1);
    expect(streams, [closed]);
    expect(nativeCloses, 1);
  });

  test('a throwing closed callback cannot prevent native cleanup', () async {
    final channel = await createChannel();
    channel.onDataChannelState = (_) => throw StateError('listener failed');
    await expectLater(channel.close(), throwsStateError);
    expect(nativeCloses, 1);
  });
}

import 'dart:async';

import 'package:flutter/services.dart';

import 'package:webrtc_interface/webrtc_interface.dart';

import 'utils.dart';

final _typeStringToMessageType = <String, MessageType>{
  'text': MessageType.text,
  'binary': MessageType.binary
};

/// A class that represents a WebRTC datachannel.
/// Can send and receive text and binary messages.
class RTCDataChannelNative extends RTCDataChannel {
  RTCDataChannelNative(
      this._peerConnectionId, this._label, this._dataChannelId, this._flutterId,
      {RTCDataChannelState? state}) {
    stateChangeStream = _stateChangeController.stream;
    messageStream = _messageController.stream;
    if (state != null) {
      _state = state;
    }
    _eventSubscription = _eventChannelFor(_peerConnectionId, _flutterId)
        .receiveBroadcastStream()
        .listen(eventListener, onError: errorListener);
  }
  final String _peerConnectionId;
  final String _label;
  int _bufferedAmount = 0;
  @override
  // ignore: overridden_fields
  int? bufferedAmountLowThreshold;

  /// Id for the datachannel in the Flutter <-> Native layer.
  final String _flutterId;

  int? _dataChannelId;
  RTCDataChannelState? _state;
  RTCDataChannelState _reportedState =
      RTCDataChannelState.RTCDataChannelConnecting;
  bool _emittingState = false;
  StreamSubscription<dynamic>? _eventSubscription;
  Completer<void>? _closeCompleter;

  /// Whether close() has run on this channel. Owners use it to drop channels
  /// they no longer have to close.
  bool get isClosed => _closeCompleter != null;

  @override
  RTCDataChannelState? get state => _state;

  @override
  int? get id => _dataChannelId;

  /// Get label.
  @override
  String? get label => _label;

  @override
  int? get bufferedAmount => _bufferedAmount;

  final _stateChangeController =
      StreamController<RTCDataChannelState>.broadcast(sync: true);
  final _messageController =
      StreamController<RTCDataChannelMessage>.broadcast(sync: true);

  // The native side also reports the current state when it registers its
  // observer, which can repeat a real change or arrive after a later one.
  void _reportState(RTCDataChannelState state) {
    if (state.index <= _reportedState.index) return;
    _state = _reportedState = state;
    onDataChannelState?.call(state);
    // The callback can synchronously close the channel before we add open.
    if (_reportedState != state || _emittingState) return;

    // A synchronous stream listener can also call close(). Finish delivering
    // the current event to all listeners before sending the terminal state.
    _emittingState = true;
    try {
      _stateChangeController.add(state);
      if (_reportedState != state) {
        _stateChangeController.add(_reportedState);
      }
    } finally {
      _emittingState = false;
    }
  }

  /// RTCDataChannel event listener.
  void eventListener(dynamic event) {
    // Nothing to report once the channel is closed. The later checks cover the
    // other case, where the app's callback closes this channel or its peer
    // connection while the event is being delivered.
    if (isClosed || _state == RTCDataChannelState.RTCDataChannelClosed) {
      return;
    }
    final Map<dynamic, dynamic> map = event;
    switch (map['event']) {
      case 'dataChannelStateChanged':
        if (map['id'] != -1) _dataChannelId = map['id'];
        _reportState(rtcDataChannelStateForString(map['state']));
        break;
      case 'dataChannelReceiveMessage':
        _dataChannelId = map['id'];
        // Only an open channel delivers messages.
        _reportState(RTCDataChannelState.RTCDataChannelOpen);
        if (isClosed) return;

        var type = _typeStringToMessageType[map['type']];
        dynamic data = map['data'];
        RTCDataChannelMessage message;
        if (type == MessageType.binary) {
          message = RTCDataChannelMessage.fromBinary(data);
        } else {
          message = RTCDataChannelMessage(data);
        }

        onMessage?.call(message);

        if (!_messageController.isClosed) {
          _messageController.add(message);
        }
        break;

      case 'dataChannelBufferedAmountChange':
        _bufferedAmount = map['bufferedAmount'];
        if (bufferedAmountLowThreshold != null) {
          if (_bufferedAmount <= bufferedAmountLowThreshold!) {
            onBufferedAmountLow?.call(_bufferedAmount);
          }
        }
        onBufferedAmountChange?.call(_bufferedAmount, map['changedAmount']);
        break;
    }
  }

  EventChannel _eventChannelFor(String peerConnectionId, String flutterId) {
    return EventChannel(
        'FlutterWebRTC/dataChannelEvent$peerConnectionId$flutterId');
  }

  void errorListener(Object obj) {
    if (obj is Exception) {
      throw obj;
    }
  }

  @override
  Future<int> getBufferedAmount() async {
    final Map<dynamic, dynamic> response = await WebRTC.invokeMethod(
        'dataChannelGetBufferedAmount', <String, dynamic>{
      'peerConnectionId': _peerConnectionId,
      'dataChannelId': _flutterId
    });
    _bufferedAmount = response['bufferedAmount'];
    return _bufferedAmount;
  }

  @override
  Future<void> send(RTCDataChannelMessage message) async {
    if (isClosed || _state == RTCDataChannelState.RTCDataChannelClosed) {
      throw Exception('Can\'t send: The RTCDataChannel is closed');
    }
    await WebRTC.invokeMethod('dataChannelSend', <String, dynamic>{
      'peerConnectionId': _peerConnectionId,
      'dataChannelId': _flutterId,
      'type': message.isBinary ? 'binary' : 'text',
      'data': message.isBinary ? message.binary : message.text,
    });
  }

  @override
  Future<void> close() {
    final pending = _closeCompleter;
    if (pending != null) return pending.future;

    // Publish the future before onDataChannelState can call close() again.
    final completer = _closeCompleter = Completer<void>();
    completer.complete(_close());
    return completer.future;
  }

  Future<void> _close() async {
    try {
      _reportState(RTCDataChannelState.RTCDataChannelClosed);
    } finally {
      try {
        await _eventSubscription?.cancel();
      } finally {
        // A paused listener must not delay native teardown.
        unawaited(_stateChangeController.close());
        unawaited(_messageController.close());
        await WebRTC.invokeMethod('dataChannelClose', <String, dynamic>{
          'peerConnectionId': _peerConnectionId,
          'dataChannelId': _flutterId
        });
      }
    }
  }
}

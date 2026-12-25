package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;

import io.flutter.plugin.common.BinaryMessenger;

import java.nio.ByteBuffer;
import java.util.HashMap;
import java.util.Map;

import org.junit.Test;
import org.webrtc.PeerConnection;

public class PeerConnectionObserverTest {
  private static class FakeMessenger implements BinaryMessenger {
    final Map<String, BinaryMessageHandler> handlers = new HashMap<>();

    @Override
    public void send(String channel, ByteBuffer message) {}

    @Override
    public void send(String channel, ByteBuffer message, BinaryReply callback) {}

    @Override
    public void setMessageHandler(String channel, BinaryMessageHandler handler) {
      handlers.put(channel, handler);
    }
  }

  @Test
  public void registersEventChannelOnlyOnceConnected() {
    FakeMessenger messenger = new FakeMessenger();
    String channel = "FlutterWebRTC/peerConnectionEventid";

    PeerConnectionObserver observer = new PeerConnectionObserver(null, null, messenger, "id");
    assertNull(messenger.handlers.get(channel));

    observer.setPeerConnection(new PeerConnection(() -> 1L));
    assertNotNull(messenger.handlers.get(channel));
  }
}

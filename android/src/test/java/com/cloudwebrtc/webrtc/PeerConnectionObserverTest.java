package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMethodCodec;

import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.junit.Test;
import org.webrtc.DataChannel;
import org.webrtc.MediaStreamTrack;
import org.webrtc.PeerConnection;
import org.webrtc.RtpCapabilities;

public class PeerConnectionObserverTest {
  private static class FakeMessenger implements BinaryMessenger {
    final Map<String, BinaryMessageHandler> handlers = new HashMap<>();
    final List<ByteBuffer> sent = new ArrayList<>();

    @Override
    public void send(String channel, ByteBuffer message) {
      sent.add(message);
    }

    @Override
    public void send(String channel, ByteBuffer message, BinaryReply callback) {}

    @Override
    public void setMessageHandler(String channel, BinaryMessageHandler handler) {
      handlers.put(channel, handler);
    }
  }

  /** Reports open only once registered, so a state query made before registering fails the test. */
  private static class OpenedDataChannel extends DataChannel {
    private boolean observed;

    OpenedDataChannel() {
      super(1L);
    }

    @Override
    public void registerObserver(Observer observer) {
      observed = true;
    }

    @Override
    public State state() {
      return observed ? State.OPEN : State.CONNECTING;
    }

    @Override
    public int id() {
      return 1;
    }

    @Override
    public String label() {
      return "data";
    }
  }

  private static class IgnoredResult implements MethodChannel.Result {
    @Override
    public void success(Object result) {}

    @Override
    public void error(String code, String message, Object details) {}

    @Override
    public void notImplemented() {}
  }

  private static List<Object> listenToDataChannel(FakeMessenger messenger) {
    String name = null;
    for (String channel : messenger.handlers.keySet()) {
      if (channel.startsWith("FlutterWebRTC/dataChannelEvent")) {
        name = channel;
      }
    }
    assertNotNull(name);

    ByteBuffer listen =
        StandardMethodCodec.INSTANCE.encodeMethodCall(new MethodCall("listen", null));
    listen.rewind();
    messenger.handlers.get(name).onMessage(listen, reply -> {});

    List<Object> events = new ArrayList<>();
    for (ByteBuffer message : messenger.sent) {
      message.rewind();
      events.add(StandardMethodCodec.INSTANCE.decodeEnvelope(message));
    }
    return events;
  }

  private static void assertReportsOpen(FakeMessenger messenger) {
    List<Object> events = listenToDataChannel(messenger);
    assertEquals(events.toString(), 1, events.size());
    Map<?, ?> event = (Map<?, ?>) events.get(0);
    assertEquals("dataChannelStateChanged", event.get("event"));
    assertEquals("open", event.get("state"));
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

  private static Map<String, Object> codec(String mimeType, int clockRate) {
    Map<String, Object> codec = new HashMap<>();
    codec.put("mimeType", mimeType);
    codec.put("clockRate", clockRate);
    return codec;
  }

  @Test
  public void readsTheChannelsOfAnAudioCodec() {
    Map<String, Object> opus = codec("audio/opus", 48000);
    opus.put("channels", 2);
    opus.put("sdpFmtpLine", "minptime=10;useinbandfec=1");
    Map<String, String> parameters = new HashMap<>();
    parameters.put("minptime", "10");
    parameters.put("useinbandfec", "1");

    RtpCapabilities.CodecCapability capability = PeerConnectionObserver.toCodecCapability(opus);

    assertEquals("opus", capability.name);
    assertEquals(MediaStreamTrack.MediaType.MEDIA_TYPE_AUDIO, capability.kind);
    assertEquals(Integer.valueOf(48000), capability.clockRate);
    assertEquals(parameters, capability.parameters);
    assertEquals(Integer.valueOf(2), capability.numChannels);
  }

  @Test
  public void treatsAnEmptySdpFmtpLineAsAbsent() {
    Map<String, Object> vp8 = codec("video/VP8", 90000);
    vp8.put("sdpFmtpLine", new String(""));

    assertEquals(new HashMap<>(), PeerConnectionObserver.toCodecCapability(vp8).parameters);
  }

  @Test
  public void leavesAVideoCodecWithoutChannels() {
    RtpCapabilities.CodecCapability capability =
        PeerConnectionObserver.toCodecCapability(codec("video/VP8", 90000));

    assertEquals(MediaStreamTrack.MediaType.MEDIA_TYPE_VIDEO, capability.kind);
    assertNull(capability.numChannels);
    assertEquals(new HashMap<>(), capability.parameters);
  }

  @Test
  public void reportsCreatedDataChannelThatIsAlreadyOpen() {
    FakeMessenger messenger = new FakeMessenger();
    PeerConnectionObserver observer = new PeerConnectionObserver(null, null, messenger, "id");
    observer.setPeerConnection(new PeerConnection(() -> 1L) {
      @Override
      public DataChannel createDataChannel(String label, DataChannel.Init init) {
        return new OpenedDataChannel();
      }
    });

    observer.createDataChannel("data", null, new IgnoredResult());

    assertReportsOpen(messenger);
  }

  @Test
  public void reportsReceivedDataChannelThatIsAlreadyOpen() {
    FakeMessenger messenger = new FakeMessenger();
    PeerConnectionObserver observer = new PeerConnectionObserver(null, null, messenger, "id");

    observer.onDataChannel(new OpenedDataChannel());

    assertReportsOpen(messenger);
  }
}

package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;

import io.flutter.plugin.common.BinaryMessenger;

import java.nio.ByteBuffer;
import java.util.HashMap;
import java.util.Map;

import org.junit.Test;
import org.webrtc.MediaStreamTrack;
import org.webrtc.PeerConnection;
import org.webrtc.RtpCapabilities;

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
}

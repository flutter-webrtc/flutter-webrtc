package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertEquals;

import com.cloudwebrtc.webrtc.utils.ConstraintsMap;

import org.junit.Test;
import org.webrtc.IceCandidate;

public class MethodCallHandlerImplTest {
  private static final String SDP =
      "candidate:1 1 udp 2130706431 127.0.0.1 50000 typ host generation 0";

  private static IceCandidate toIceCandidate(String sdpMid, Integer sdpMLineIndex) {
    ConstraintsMap map = new ConstraintsMap();
    map.putString("candidate", SDP);
    map.putString("sdpMid", sdpMid);
    if (sdpMLineIndex == null) {
      map.putNull("sdpMLineIndex");
    } else {
      map.putInt("sdpMLineIndex", sdpMLineIndex);
    }
    return MethodCallHandlerImpl.toIceCandidate(map);
  }

  @Test
  public void usesTheMLineIndexWhenSdpMidIsNull() {
    IceCandidate candidate = toIceCandidate(null, 2);
    assertEquals("", candidate.sdpMid);
    assertEquals(2, candidate.sdpMLineIndex);
  }

  @Test
  public void usesSdpMidWhenTheMLineIndexIsNull() {
    IceCandidate candidate = toIceCandidate("audio", null);
    assertEquals("audio", candidate.sdpMid);
    assertEquals(0, candidate.sdpMLineIndex);
  }

  @Test
  public void keepsBothFields() {
    IceCandidate candidate = toIceCandidate("audio", 1);
    assertEquals("audio", candidate.sdpMid);
    assertEquals(1, candidate.sdpMLineIndex);
    assertEquals(SDP, candidate.sdp);
  }
}

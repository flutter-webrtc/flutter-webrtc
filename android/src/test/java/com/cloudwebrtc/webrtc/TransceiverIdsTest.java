package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertSame;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import org.junit.Test;

public class TransceiverIdsTest {
  /** Stands in for an RtpTransceiver, of which the list holds a new object on every read. */
  private static final class Transceiver {
    final String senderId;
    final String mid;

    Transceiver(String senderId, String mid) {
      this.senderId = senderId;
      this.mid = mid;
    }
  }

  private final TransceiverIds<Transceiver> ids =
      new TransceiverIds<>(
          new TransceiverIds.Reader<Transceiver>() {
            @Override
            public String senderId(Transceiver transceiver) {
              return transceiver.senderId;
            }

            @Override
            public String mid(Transceiver transceiver) {
              return transceiver.mid;
            }
          });

  @Test
  public void findsTheCurrentObjectOfATransceiverAddedBeforeTheListWasRead() {
    ids.put("generated", new Transceiver("sender-a", null));
    Transceiver current = new Transceiver("sender-a", null);
    List<Transceiver> list = Arrays.asList(new Transceiver("sender-b", null), current);

    assertSame(current, ids.find("generated", list));
  }

  @Test
  public void keepsFindingATransceiverOnceItHasAMid() {
    ids.put("generated", new Transceiver("sender-a", null));
    Transceiver current = new Transceiver("sender-a", "0");

    assertSame(current, ids.find("generated", Collections.singletonList(current)));
  }

  @Test
  public void findsATransceiverByItsMid() {
    Transceiver current = new Transceiver("sender-a", "1");
    List<Transceiver> list = Arrays.asList(new Transceiver("sender-b", "0"), current);

    assertSame(current, ids.find("1", list));
  }

  @Test
  public void findsNothingForAnUnknownId() {
    List<Transceiver> list = Collections.singletonList(new Transceiver("sender-a", null));

    assertNull(ids.find("unknown", list));
  }

  @Test
  public void findsNothingOnceTheTransceiverIsGone() {
    ids.put("generated", new Transceiver("sender-a", null));

    assertNull(ids.find("generated", Collections.singletonList(new Transceiver("sender-b", null))));
  }

  @Test
  public void forgetsGeneratedIdsWhenCleared() {
    ids.put("generated", new Transceiver("sender-a", null));
    ids.clear();

    assertNull(ids.find("generated", Collections.singletonList(new Transceiver("sender-a", null))));
  }
}

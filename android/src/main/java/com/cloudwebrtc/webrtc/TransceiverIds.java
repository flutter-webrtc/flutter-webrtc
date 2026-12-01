package com.cloudwebrtc.webrtc;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Thread-safe record of the transceivers that were handed to Dart under a
 * generated id, which is every transceiver that had no mid yet.
 *
 * PeerConnection.getTransceivers() disposes every RtpTransceiver it returned
 * before, so a transceiver kept across calls stops working as soon as anything
 * reads the list. Only the id of each transceiver's sender is kept here, and
 * the transceiver is found again among the current ones whenever it is needed.
 */
final class TransceiverIds<T> {
  /** Reads the ids a transceiver is found by. */
  interface Reader<T> {
    String senderId(T transceiver);

    String mid(T transceiver);
  }

  private final Reader<T> reader;
  private final Map<String, String> senderIds = new HashMap<>();

  TransceiverIds(Reader<T> reader) {
    this.reader = reader;
  }

  synchronized void put(String transceiverId, T transceiver) {
    senderIds.put(transceiverId, reader.senderId(transceiver));
  }

  /**
   * Finds the transceiver known to Dart as transceiverId among current, the
   * transceivers the peer connection has just returned. An id that was not
   * generated here is the transceiver's mid.
   */
  synchronized T find(String transceiverId, List<T> current) {
    String senderId = senderIds.get(transceiverId);
    for (T transceiver : current) {
      boolean found =
          senderId != null
              ? senderId.equals(reader.senderId(transceiver))
              : transceiverId.equals(reader.mid(transceiver));
      if (found) {
        return transceiver;
      }
    }
    return null;
  }

  synchronized void clear() {
    senderIds.clear();
  }
}

package com.cloudwebrtc.webrtc.utils;

import androidx.annotation.Nullable;

import java.util.LinkedHashMap;
import java.util.Map;

/** Builds the WebRTC field trial string passed to PeerConnectionFactory.initialize(). */
public final class FieldTrials {
  private FieldTrials() {}

  /**
   * Appends the "Name/Value/" pairs of the `fieldTrials` initialize() option
   * to the trials that the dedicated options already turned on.
   *
   * <p>A missing trailing "/" is added. A trial that is already set to the same
   * value is kept once. libwebrtc rejects a string that sets one trial to two
   * values, so that, like a malformed string, throws.
   *
   * @throws IllegalArgumentException if {@code extra} is malformed or gives a
   *     trial a different value than {@code fieldTrials} or than itself.
   */
  public static String append(String fieldTrials, @Nullable String extra) {
    if (extra == null || extra.isEmpty()) {
      return fieldTrials;
    }
    String trials = extra.endsWith("/") ? extra : extra + "/";
    String[] parts = trials.substring(0, trials.length() - 1).split("/", -1);
    boolean malformed = parts.length % 2 != 0;
    for (String part : parts) {
      malformed = malformed || part.isEmpty();
    }
    if (malformed) {
      throw new IllegalArgumentException("malformed fieldTrials: " + extra);
    }
    Map<String, String> values = new LinkedHashMap<>();
    String[] existing = fieldTrials.split("/");
    for (int i = 0; i + 1 < existing.length; i += 2) {
      values.put(existing[i], existing[i + 1]);
    }
    StringBuilder result = new StringBuilder(fieldTrials);
    for (int i = 0; i < parts.length; i += 2) {
      String previous = values.get(parts[i]);
      if (previous == null) {
        values.put(parts[i], parts[i + 1]);
        result.append(parts[i]).append('/').append(parts[i + 1]).append('/');
      } else if (!previous.equals(parts[i + 1])) {
        throw new IllegalArgumentException("fieldTrials gives " + parts[i] + " the value "
                + parts[i + 1] + ", but it is already set to " + previous);
      }
    }
    return result.toString();
  }
}

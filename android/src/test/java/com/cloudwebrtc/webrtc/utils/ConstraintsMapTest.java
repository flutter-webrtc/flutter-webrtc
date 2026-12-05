package com.cloudwebrtc.webrtc.utils;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

import org.junit.Test;

public class ConstraintsMapTest {
  private static ConstraintsMap constraints(String key, Object value) {
    Map<String, Object> map = new HashMap<>();
    map.put(key, value);
    return new ConstraintsMap(map);
  }

  private static Map<String, Object> constrain(String key, Object value) {
    Map<String, Object> map = new HashMap<>();
    map.put(key, value);
    return map;
  }

  @Test
  public void readsAPlainString() {
    assertEquals("1", constraints("deviceId", "1").getConstrainString("deviceId"));
  }

  @Test
  public void readsExact() {
    assertEquals("1", constraints("deviceId", constrain("exact", "1")).getConstrainString("deviceId"));
  }

  @Test
  public void readsIdeal() {
    assertEquals(
        "user", constraints("facingMode", constrain("ideal", "user")).getConstrainString("facingMode"));
  }

  @Test
  public void prefersExactOverIdeal() {
    Map<String, Object> value = constrain("exact", "environment");
    value.put("ideal", "user");
    assertEquals("environment", constraints("facingMode", value).getConstrainString("facingMode"));
  }

  @Test
  public void returnsNullForOtherShapes() {
    assertNull(constraints("deviceId", null).getConstrainString("deviceId"));
    assertNull(new ConstraintsMap().getConstrainString("deviceId"));
    assertNull(constraints("deviceId", 1).getConstrainString("deviceId"));
    assertNull(constraints("deviceId", Arrays.asList("1", "2")).getConstrainString("deviceId"));
    assertNull(constraints("deviceId", constrain("exact", 1)).getConstrainString("deviceId"));
  }
}

package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import com.cloudwebrtc.webrtc.utils.ConstraintsMap;

import java.util.HashMap;
import java.util.Map;

import org.junit.Test;

public class GetUserMediaImplTest {
  private static ConstraintsMap video(String key, Object value) {
    Map<String, Object> map = new HashMap<>();
    map.put(key, value);
    return new ConstraintsMap(map);
  }

  private static Map<String, Object> ideal(Object value) {
    Map<String, Object> map = new HashMap<>();
    map.put("ideal", value);
    return map;
  }

  @Test
  public void readsPlainValues() {
    assertEquals(Integer.valueOf(640), GetUserMediaImpl.getConstrainInt(video("width", 640), "width"));
    assertEquals(Integer.valueOf(30), GetUserMediaImpl.getConstrainInt(video("frameRate", 29.97), "frameRate"));
    assertEquals(Integer.valueOf(480), GetUserMediaImpl.getConstrainInt(video("height", "480"), "height"));
  }

  @Test
  public void readsIdeal() {
    assertEquals(Integer.valueOf(1280), GetUserMediaImpl.getConstrainInt(video("width", ideal(1280)), "width"));
    assertEquals(Integer.valueOf(15), GetUserMediaImpl.getConstrainInt(video("frameRate", ideal(14.6)), "frameRate"));
    assertEquals(Integer.valueOf(720), GetUserMediaImpl.getConstrainInt(video("height", ideal("720")), "height"));
  }

  @Test
  public void readsIdealNextToMinAndMax() {
    Map<String, Object> width = ideal(640);
    width.put("min", 320);
    width.put("max", 1920);
    assertEquals(Integer.valueOf(640), GetUserMediaImpl.getConstrainInt(video("width", width), "width"));
  }

  @Test
  public void returnsNullWithoutAValue() {
    assertNull(GetUserMediaImpl.getConstrainInt(null, "width"));
    assertNull(GetUserMediaImpl.getConstrainInt(new ConstraintsMap(), "width"));
    assertNull(GetUserMediaImpl.getConstrainInt(video("width", new HashMap<String, Object>()), "width"));
  }
}

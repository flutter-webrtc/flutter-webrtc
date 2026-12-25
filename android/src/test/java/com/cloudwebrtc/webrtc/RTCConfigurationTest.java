package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import com.cloudwebrtc.webrtc.utils.ConstraintsMap;

import java.lang.reflect.Method;
import java.util.HashMap;
import java.util.Map;

import org.junit.Test;
import org.webrtc.PeerConnection.RTCConfiguration;

public class RTCConfigurationTest {
  private static RTCConfiguration parse(Map<String, Object> configuration) throws Exception {
    Method method =
        MethodCallHandlerImpl.class.getDeclaredMethod("parseRTCConfiguration", ConstraintsMap.class);
    method.setAccessible(true);
    return (RTCConfiguration)
        method.invoke(new MethodCallHandlerImpl(null, null, null), new ConstraintsMap(configuration));
  }

  private static boolean implicitRollback(Object value) throws Exception {
    Map<String, Object> configuration = new HashMap<>();
    configuration.put("enableImplicitRollback", value);
    return parse(configuration).enableImplicitRollback;
  }

  @Test
  public void readsEnableImplicitRollback() throws Exception {
    assertTrue(implicitRollback(true));
  }

  @Test
  public void keepsImplicitRollbackOffByDefault() throws Exception {
    assertFalse(parse(new HashMap<>()).enableImplicitRollback);
    assertFalse(implicitRollback(false));
    assertFalse(implicitRollback("true"));
  }
}

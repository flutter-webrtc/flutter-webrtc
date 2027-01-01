package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;

import android.app.Activity;
import android.content.Context;

import androidx.annotation.Nullable;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.junit.Test;
import org.webrtc.FrameCryptor;
import org.webrtc.FrameCryptorAlgorithm;
import org.webrtc.FrameCryptorKeyProvider;
import org.webrtc.MediaStream;
import org.webrtc.MediaStreamTrack;
import org.webrtc.PeerConnectionFactory;

public class FlutterRTCFrameCryptorTest {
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

  private static class FakeStateProvider implements StateProvider {
    private final FakeMessenger messenger;
    private final Map<String, PeerConnectionObserver> peerConnections = new HashMap<>();

    FakeStateProvider(FakeMessenger messenger) {
      this.messenger = messenger;
    }

    void putPeerConnection(String id, PeerConnectionObserver observer) {
      peerConnections.put(id, observer);
    }

    @Override
    public boolean putLocalStream(String streamId, MediaStream stream) {
      return false;
    }

    @Override
    public boolean putLocalTrack(String trackId, LocalTrack track) {
      return false;
    }

    @Override
    public LocalTrack getLocalTrack(String trackId) {
      return null;
    }

    @Override
    public void onRemoteTrackAdded(
        String peerConnectionId, String streamId, MediaStreamTrack track) {}

    @Override
    public String getNextStreamUUID() {
      return "stream-uuid";
    }

    @Override
    public String getNextTrackUUID() {
      return "track-uuid";
    }

    @Override
    public PeerConnectionFactory getPeerConnectionFactory() {
      return null;
    }

    @Override
    public PeerConnectionObserver getPeerConnectionObserver(String peerConnectionId) {
      return peerConnections.get(peerConnectionId);
    }

    @Override
    @Nullable
    public Activity getActivity() {
      return null;
    }

    @Override
    @Nullable
    public Context getApplicationContext() {
      return null;
    }

    @Override
    public BinaryMessenger getMessenger() {
      return messenger;
    }
  }

  private static class RecordingResult implements MethodChannel.Result {
    int successCount;
    Object successValue;
    int errorCount;
    String errorCode;
    String errorMessage;

    @Override
    public void success(@Nullable Object result) {
      successCount++;
      successValue = result;
    }

    @Override
    public void error(
        String errorCode, @Nullable String errorMessage, @Nullable Object errorDetails) {
      errorCount++;
      this.errorCode = errorCode;
      this.errorMessage = errorMessage;
    }

    @Override
    public void notImplemented() {
      throw new AssertionError("Unexpected notImplemented()");
    }
  }

  private static class FakeFrameCryptor extends FrameCryptor {
    Observer observer;

    FakeFrameCryptor() {
      super(1L);
    }

    @Override
    public void setObserver(Observer observer) {
      this.observer = observer;
    }
  }

  private static class FakeReceiver implements FlutterRTCFrameCryptor.ResolvedReceiver {
    final List<String> boundParticipants = new ArrayList<>();
    final List<FrameCryptorAlgorithm> boundAlgorithms = new ArrayList<>();
    final List<FrameCryptorKeyProvider> boundKeyProviders = new ArrayList<>();
    private final boolean returnNullCryptor;
    FakeFrameCryptor lastCreated;

    FakeReceiver() {
      this(false);
    }

    FakeReceiver(boolean returnNullCryptor) {
      this.returnNullCryptor = returnNullCryptor;
    }

    @Override
    @Nullable
    public FrameCryptor createFrameCryptor(
        PeerConnectionFactory factory,
        String participantId,
        FrameCryptorAlgorithm algorithm,
        FrameCryptorKeyProvider keyProvider) {
      boundParticipants.add(participantId);
      boundAlgorithms.add(algorithm);
      boundKeyProviders.add(keyProvider);
      if (returnNullCryptor) {
        return null;
      }
      lastCreated = new FakeFrameCryptor();
      return lastCreated;
    }
  }

  private static class FakeReceiverLookup implements FlutterRTCFrameCryptor.ReceiverLookup {
    final Map<String, FlutterRTCFrameCryptor.ResolvedTransceiver> transceivers = new HashMap<>();
    final Map<String, FlutterRTCFrameCryptor.ResolvedReceiver> receivers = new HashMap<>();
    final List<String> transceiverLookups = new ArrayList<>();
    final List<String> receiverLookups = new ArrayList<>();

    void putTransceiver(
        String transceiverId, @Nullable FlutterRTCFrameCryptor.ResolvedReceiver receiver) {
      transceivers.put(transceiverId, new FlutterRTCFrameCryptor.ResolvedTransceiver(receiver));
    }

    void putReceiver(String receiverId, FlutterRTCFrameCryptor.ResolvedReceiver receiver) {
      receivers.put(receiverId, receiver);
    }

    @Override
    @Nullable
    public FlutterRTCFrameCryptor.ResolvedTransceiver findTransceiver(
        PeerConnectionObserver pco, String transceiverId) {
      transceiverLookups.add(transceiverId);
      return transceivers.get(transceiverId);
    }

    @Override
    @Nullable
    public FlutterRTCFrameCryptor.ResolvedReceiver findReceiver(
        PeerConnectionObserver pco, String receiverId) {
      receiverLookups.add(receiverId);
      return receivers.get(receiverId);
    }
  }

  private static Map<String, Object> receiverCryptorParams(
      @Nullable String rtpReceiverId,
      @Nullable String rtpTransceiverId,
      boolean includeTransceiverKey) {
    Map<String, Object> params = new HashMap<>();
    params.put("peerConnectionId", "pc-1");
    params.put("keyProviderId", "kp-1");
    params.put("participantId", "participant-1");
    params.put("algorithm", 0);
    params.put("type", "receiver");
    params.put("rtpReceiverId", rtpReceiverId);
    if (includeTransceiverKey) {
      params.put("rtpTransceiverId", rtpTransceiverId);
    }
    return params;
  }

  private static class Harness {
    final FakeMessenger messenger = new FakeMessenger();
    final FakeStateProvider stateProvider = new FakeStateProvider(messenger);
    final FakeReceiverLookup lookup = new FakeReceiverLookup();
    final FrameCryptorKeyProvider keyProvider = new FrameCryptorKeyProvider(1L);
    final FlutterRTCFrameCryptor frameCryptor;

    Harness() {
      PeerConnectionObserver pco = new PeerConnectionObserver(null, null, messenger, "pc-1");
      stateProvider.putPeerConnection("pc-1", pco);
      frameCryptor = new FlutterRTCFrameCryptor(stateProvider, lookup);
      frameCryptor.keyProviders.put("kp-1", keyProvider);
    }

    RecordingResult createReceiverCryptor(
        @Nullable String rtpReceiverId,
        @Nullable String rtpTransceiverId,
        boolean includeTransceiverKey) {
      RecordingResult result = new RecordingResult();
      MethodCall call =
          new MethodCall(
              "frameCryptorFactoryCreateFrameCryptor",
              receiverCryptorParams(rtpReceiverId, rtpTransceiverId, includeTransceiverKey));
      assertTrue(frameCryptor.handleMethodCall(call, result));
      return result;
    }
  }

  @Test
  public void selectsIntendedReceiverWhenTwoTransceiversShareReceiverId() {
    Harness harness = new Harness();
    FakeReceiver firstReceiver = new FakeReceiver();
    FakeReceiver secondReceiver = new FakeReceiver();
    harness.lookup.putTransceiver("sender-1:TR_shared", firstReceiver);
    harness.lookup.putTransceiver("sender-2:TR_shared", secondReceiver);
    // Legacy receiver lookup returns the first receiver for the duplicated ID.
    harness.lookup.putReceiver("TR_shared", firstReceiver);

    RecordingResult secondResult =
        harness.createReceiverCryptor("TR_shared", "sender-2:TR_shared", true);

    assertEquals(1, secondResult.successCount);
    assertEquals(0, secondResult.errorCount);
    assertTrue(harness.lookup.receiverLookups.isEmpty());
    assertEquals(0, firstReceiver.boundParticipants.size());
    assertEquals(1, secondReceiver.boundParticipants.size());
    assertEquals("participant-1", secondReceiver.boundParticipants.get(0));
    assertEquals(FrameCryptorAlgorithm.AES_GCM, secondReceiver.boundAlgorithms.get(0));
    assertSame(harness.keyProvider, secondReceiver.boundKeyProviders.get(0));

    @SuppressWarnings("unchecked")
    String secondId = (String) ((Map<String, Object>) secondResult.successValue).get("frameCryptorId");
    assertNotNull(secondId);
    assertSame(secondReceiver.lastCreated, harness.frameCryptor.frameCryptos.get(secondId));
    assertSame(
        harness.frameCryptor.frameCryptoObservers.get(secondId),
        secondReceiver.lastCreated.observer);
    assertNotNull(harness.messenger.handlers.get("FlutterWebRTC/frameCryptorEvent" + secondId));

    RecordingResult firstResult =
        harness.createReceiverCryptor("TR_shared", "sender-1:TR_shared", true);

    assertEquals(1, firstResult.successCount);
    assertEquals(0, firstResult.errorCount);
    assertTrue(harness.lookup.receiverLookups.isEmpty());
    assertEquals(1, firstReceiver.boundParticipants.size());
    assertEquals(1, secondReceiver.boundParticipants.size());
  }

  @Test
  public void failsRetiredTransceiverIdWithoutBindingToReplacement() {
    Harness harness = new Harness();
    FakeReceiver replacementReceiver = new FakeReceiver();
    // Old transceiver "sender-1:TR_shared" is gone after renegotiation; replacement shares the ID.
    harness.lookup.putTransceiver("sender-2:TR_shared", replacementReceiver);
    harness.lookup.putReceiver("TR_shared", replacementReceiver);

    RecordingResult result =
        harness.createReceiverCryptor("TR_shared", "sender-1:TR_shared", true);

    assertEquals(0, result.successCount);
    assertEquals(1, result.errorCount);
    assertEquals("frameCryptorFactoryCreateFrameCryptorFailed", result.errorCode);
    assertEquals(1, harness.lookup.transceiverLookups.size());
    assertEquals("sender-1:TR_shared", harness.lookup.transceiverLookups.get(0));
    assertTrue(harness.lookup.receiverLookups.isEmpty());
    assertTrue(replacementReceiver.boundParticipants.isEmpty());
    assertTrue(harness.frameCryptor.frameCryptos.isEmpty());
    assertTrue(harness.frameCryptor.frameCryptoObservers.isEmpty());
    assertTrue(harness.messenger.handlers.isEmpty());
  }

  @Test
  public void legacyPathWorksWithoutTransceiverId() {
    Harness harness = new Harness();
    FakeReceiver legacyReceiver = new FakeReceiver();
    harness.lookup.putReceiver("TR_shared", legacyReceiver);

    RecordingResult omittedKeyResult = harness.createReceiverCryptor("TR_shared", null, false);
    assertEquals(1, omittedKeyResult.successCount);
    assertEquals(0, omittedKeyResult.errorCount);

    RecordingResult nullKeyResult = harness.createReceiverCryptor("TR_shared", null, true);
    assertEquals(1, nullKeyResult.successCount);
    assertEquals(0, nullKeyResult.errorCount);

    assertTrue(harness.lookup.transceiverLookups.isEmpty());
    assertEquals(2, harness.lookup.receiverLookups.size());
    assertEquals(2, legacyReceiver.boundParticipants.size());
    assertEquals(2, harness.frameCryptor.frameCryptos.size());
    assertEquals(2, harness.frameCryptor.frameCryptoObservers.size());
    assertEquals(2, harness.messenger.handlers.size());
  }

  @Test
  public void failsOnceAndSkipsRegistrationWhenTransceiverHasNullReceiver() {
    Harness harness = new Harness();
    FakeReceiver fallbackReceiver = new FakeReceiver();
    harness.lookup.putTransceiver("sender-1:TR_shared", null);
    harness.lookup.putReceiver("TR_shared", fallbackReceiver);

    RecordingResult result =
        harness.createReceiverCryptor("TR_shared", "sender-1:TR_shared", true);

    assertEquals(0, result.successCount);
    assertEquals(1, result.errorCount);
    assertEquals("frameCryptorFactoryCreateFrameCryptorFailed", result.errorCode);
    assertTrue(harness.lookup.receiverLookups.isEmpty());
    assertTrue(fallbackReceiver.boundParticipants.isEmpty());
    assertTrue(harness.frameCryptor.frameCryptos.isEmpty());
    assertTrue(harness.frameCryptor.frameCryptoObservers.isEmpty());
    assertTrue(harness.messenger.handlers.isEmpty());
  }

  @Test
  public void failsOnceAndSkipsRegistrationWhenLegacyReceiverIsMissingOrNull() {
    Harness harness = new Harness();

    RecordingResult missingResult = harness.createReceiverCryptor("TR_missing", null, false);
    assertEquals(0, missingResult.successCount);
    assertEquals(1, missingResult.errorCount);
    assertEquals("frameCryptorFactoryCreateFrameCryptorFailed", missingResult.errorCode);
    assertEquals(1, harness.lookup.receiverLookups.size());

    RecordingResult nullIdResult = harness.createReceiverCryptor(null, null, true);
    assertEquals(0, nullIdResult.successCount);
    assertEquals(1, nullIdResult.errorCount);
    assertEquals("frameCryptorFactoryCreateFrameCryptorFailed", nullIdResult.errorCode);
    assertEquals(1, harness.lookup.receiverLookups.size());

    assertTrue(harness.frameCryptor.frameCryptos.isEmpty());
    assertTrue(harness.frameCryptor.frameCryptoObservers.isEmpty());
    assertTrue(harness.messenger.handlers.isEmpty());
  }

  @Test
  public void failsOnceAndSkipsRegistrationWhenNativeFactoryReturnsNull() {
    Harness harness = new Harness();
    FakeReceiver failingReceiver = new FakeReceiver(true);
    harness.lookup.putTransceiver("sender-1:TR_shared", failingReceiver);

    RecordingResult result =
        harness.createReceiverCryptor("TR_shared", "sender-1:TR_shared", true);

    assertEquals(0, result.successCount);
    assertEquals(1, result.errorCount);
    assertEquals("frameCryptorFactoryCreateFrameCryptorFailed", result.errorCode);
    assertEquals(1, failingReceiver.boundParticipants.size());
    assertTrue(harness.frameCryptor.frameCryptos.isEmpty());
    assertTrue(harness.frameCryptor.frameCryptoObservers.isEmpty());
    assertTrue(harness.messenger.handlers.isEmpty());
  }
}

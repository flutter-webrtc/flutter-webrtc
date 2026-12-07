package com.cloudwebrtc.webrtc;

import org.webrtc.CandidatePairChangeEvent;
import org.webrtc.DataChannel;
import org.webrtc.IceCandidate;
import org.webrtc.IceCandidateErrorEvent;
import org.webrtc.MediaStream;
import org.webrtc.PeerConnection;
import org.webrtc.RtpReceiver;
import org.webrtc.RtpTransceiver;

/**
 * The observer WebRTC calls, on its signaling thread, for one peer connection.
 *
 * <p>A Java exception that escapes a callback reaches WebRTC's JNI check,
 * which aborts the whole app (SIGABRT in libjingle_peerconnection_so.so with
 * nothing in the Java stack). Every callback therefore runs inside a
 * try/catch here; a caught error is logged and sent to Dart as a
 * {@code nativeError} event, which reports it through FlutterError.
 */
class SafePeerConnectionObserver implements PeerConnection.Observer {
  private final PeerConnectionObserver observer;

  SafePeerConnectionObserver(PeerConnectionObserver observer) {
    this.observer = observer;
  }

  private void failed(String where, Throwable error) {
    observer.reportNativeError(where, error);
  }

  @Override
  public void onSignalingChange(PeerConnection.SignalingState newState) {
    try {
      observer.onSignalingChange(newState);
    } catch (Throwable e) {
      failed("onSignalingChange", e);
    }
  }

  @Override
  public void onIceConnectionChange(PeerConnection.IceConnectionState newState) {
    try {
      observer.onIceConnectionChange(newState);
    } catch (Throwable e) {
      failed("onIceConnectionChange", e);
    }
  }

  @Override
  public void onStandardizedIceConnectionChange(PeerConnection.IceConnectionState newState) {
    try {
      observer.onStandardizedIceConnectionChange(newState);
    } catch (Throwable e) {
      failed("onStandardizedIceConnectionChange", e);
    }
  }

  @Override
  public void onConnectionChange(PeerConnection.PeerConnectionState newState) {
    try {
      observer.onConnectionChange(newState);
    } catch (Throwable e) {
      failed("onConnectionChange", e);
    }
  }

  @Override
  public void onIceConnectionReceivingChange(boolean receiving) {
    try {
      observer.onIceConnectionReceivingChange(receiving);
    } catch (Throwable e) {
      failed("onIceConnectionReceivingChange", e);
    }
  }

  @Override
  public void onIceGatheringChange(PeerConnection.IceGatheringState newState) {
    try {
      observer.onIceGatheringChange(newState);
    } catch (Throwable e) {
      failed("onIceGatheringChange", e);
    }
  }

  @Override
  public void onIceCandidate(IceCandidate candidate) {
    try {
      observer.onIceCandidate(candidate);
    } catch (Throwable e) {
      failed("onIceCandidate", e);
    }
  }

  @Override
  public void onIceCandidateError(IceCandidateErrorEvent event) {
    try {
      observer.onIceCandidateError(event);
    } catch (Throwable e) {
      failed("onIceCandidateError", e);
    }
  }

  @Override
  public void onIceCandidatesRemoved(IceCandidate[] candidates) {
    try {
      observer.onIceCandidatesRemoved(candidates);
    } catch (Throwable e) {
      failed("onIceCandidatesRemoved", e);
    }
  }

  @Override
  public void onSelectedCandidatePairChanged(CandidatePairChangeEvent event) {
    try {
      observer.onSelectedCandidatePairChanged(event);
    } catch (Throwable e) {
      failed("onSelectedCandidatePairChanged", e);
    }
  }

  @Override
  public void onAddStream(MediaStream stream) {
    try {
      observer.onAddStream(stream);
    } catch (Throwable e) {
      failed("onAddStream", e);
    }
  }

  @Override
  public void onRemoveStream(MediaStream stream) {
    try {
      observer.onRemoveStream(stream);
    } catch (Throwable e) {
      failed("onRemoveStream", e);
    }
  }

  @Override
  public void onDataChannel(DataChannel dataChannel) {
    try {
      observer.onDataChannel(dataChannel);
    } catch (Throwable e) {
      failed("onDataChannel", e);
    }
  }

  @Override
  public void onRenegotiationNeeded() {
    try {
      observer.onRenegotiationNeeded();
    } catch (Throwable e) {
      failed("onRenegotiationNeeded", e);
    }
  }

  @Override
  public void onAddTrack(RtpReceiver receiver, MediaStream[] mediaStreams) {
    try {
      observer.onAddTrack(receiver, mediaStreams);
    } catch (Throwable e) {
      failed("onAddTrack", e);
    }
  }

  @Override
  public void onRemoveTrack(RtpReceiver receiver) {
    try {
      observer.onRemoveTrack(receiver);
    } catch (Throwable e) {
      failed("onRemoveTrack", e);
    }
  }

  @Override
  public void onTrack(RtpTransceiver transceiver) {
    try {
      observer.onTrack(transceiver);
    } catch (Throwable e) {
      failed("onTrack", e);
    }
  }
}

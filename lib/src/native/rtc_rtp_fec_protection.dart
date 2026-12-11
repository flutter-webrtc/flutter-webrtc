/// How a video sender decides how much forward error correction (FEC) to send.
///
/// Mirrors `webrtc::RtpFecProtection::Mode`. Only takes effect when FEC was
/// negotiated, e.g. FlexFEC after `WebRTC.initialize(options: {'enableFlexFec': true})`.
enum RTCFecProtectionMode {
  /// Protection is derived from the observed loss and RTT. This is the
  /// behavior when no protection is set.
  adaptive,

  /// [RTCRtpFecProtection.protectionFactor] is used regardless of loss and RTT.
  fixed,

  /// Adaptive, but never below [RTCRtpFecProtection.protectionFactor].
  minimum,

  /// No FEC packets are sent even though FEC was negotiated.
  disabled,
}

/// Non-standard, sender-wide FEC protection policy for a video sender.
///
/// Native platforms only: browsers have no equivalent, so it is not part of
/// `RTCRtpParameters`. Set it with `Helper.setFecProtection`.
class RTCRtpFecProtection {
  const RTCRtpFecProtection({
    this.mode = RTCFecProtectionMode.adaptive,
    this.protectionFactor = 0.0,
    this.keyFrameProtectionFactor,
    this.maxFecFrames,
  })  : assert(protectionFactor >= 0.0 && protectionFactor <= 1.0),
        assert(keyFrameProtectionFactor == null ||
            (keyFrameProtectionFactor >= 0.0 &&
                keyFrameProtectionFactor <= 1.0)),
        assert(
            maxFecFrames == null || (maxFecFrames >= 1 && maxFecFrames <= 6));

  /// Creates a policy from the map the native side returns.
  factory RTCRtpFecProtection.fromMap(Map<dynamic, dynamic> map) {
    return RTCRtpFecProtection(
      mode: RTCFecProtectionMode.values.byName(map['mode'] as String),
      protectionFactor: (map['protectionFactor'] as num?)?.toDouble() ?? 0.0,
      keyFrameProtectionFactor:
          (map['keyFrameProtectionFactor'] as num?)?.toDouble(),
      maxFecFrames: map['maxFecFrames'] as int?,
    );
  }

  final RTCFecProtectionMode mode;

  /// Number of FEC packets relative to media packets, in [0.0, 1.0]. Used by
  /// [RTCFecProtectionMode.fixed] and [RTCFecProtectionMode.minimum].
  ///
  /// The rate is a request, not a cap: FEC packets are rounded to whole
  /// packets per block, with at least one for any nonzero factor.
  final double protectionFactor;

  /// Protection factor for key frames; [protectionFactor] when null.
  final double? keyFrameProtectionFactor;

  /// Maximum number of frames covered by one FEC block, in [1, 6].
  final int? maxFecFrames;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'mode': mode.name,
        'protectionFactor': protectionFactor,
        if (keyFrameProtectionFactor != null)
          'keyFrameProtectionFactor': keyFrameProtectionFactor,
        if (maxFecFrames != null) 'maxFecFrames': maxFecFrames,
      };

  @override
  bool operator ==(Object other) =>
      other is RTCRtpFecProtection &&
      other.mode == mode &&
      other.protectionFactor == protectionFactor &&
      other.keyFrameProtectionFactor == keyFrameProtectionFactor &&
      other.maxFecFrames == maxFecFrames;

  @override
  int get hashCode => Object.hash(
      mode, protectionFactor, keyFrameProtectionFactor, maxFecFrames);

  @override
  String toString() => 'RTCRtpFecProtection(${toMap()})';
}

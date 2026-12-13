/// Accessibility + communication preferences (mirrors `/me/accessibility`).
class AccessibilityProfile {
  const AccessibilityProfile({
    this.ttsRate = 1.0,
    this.ttsEnabled = true,
    this.hapticEnabled = true,
    this.voiceInputEnabled = false,
    this.sentencePauseMs = 250,
    this.usesWhiteCane = false,
    this.usesAssistiveDevices = false,
    this.communicationPreference = 'verbal',
    this.consentSharePreciseLocationOnSos = true,
    this.consentNotifyTrustedContacts = true,
  });

  final double ttsRate;
  final bool ttsEnabled;
  final bool hapticEnabled;
  final bool voiceInputEnabled;
  final int sentencePauseMs;
  final bool usesWhiteCane;
  final bool usesAssistiveDevices;
  final String communicationPreference;
  final bool consentSharePreciseLocationOnSos;
  final bool consentNotifyTrustedContacts;

  factory AccessibilityProfile.fromJson(Map<String, dynamic> json) {
    return AccessibilityProfile(
      ttsRate: (json['tts_rate'] as num?)?.toDouble() ?? 1.0,
      ttsEnabled: (json['tts_enabled'] as bool?) ?? true,
      hapticEnabled: (json['haptic_enabled'] as bool?) ?? true,
      voiceInputEnabled: (json['voice_input_enabled'] as bool?) ?? false,
      sentencePauseMs: (json['sentence_pause_ms'] as num?)?.toInt() ?? 250,
      usesWhiteCane: (json['uses_white_cane'] as bool?) ?? false,
      usesAssistiveDevices: (json['uses_assistive_devices'] as bool?) ?? false,
      communicationPreference:
          (json['communication_preference'] as String?) ?? 'verbal',
      consentSharePreciseLocationOnSos:
          (json['consent_share_precise_location_on_sos'] as bool?) ?? true,
      consentNotifyTrustedContacts:
          (json['consent_notify_trusted_contacts'] as bool?) ?? true,
    );
  }

  AccessibilityProfile copyWith({
    double? ttsRate,
    bool? ttsEnabled,
    bool? hapticEnabled,
    bool? voiceInputEnabled,
    int? sentencePauseMs,
    bool? usesWhiteCane,
    bool? usesAssistiveDevices,
    String? communicationPreference,
    bool? consentSharePreciseLocationOnSos,
    bool? consentNotifyTrustedContacts,
  }) {
    return AccessibilityProfile(
      ttsRate: ttsRate ?? this.ttsRate,
      ttsEnabled: ttsEnabled ?? this.ttsEnabled,
      hapticEnabled: hapticEnabled ?? this.hapticEnabled,
      voiceInputEnabled: voiceInputEnabled ?? this.voiceInputEnabled,
      sentencePauseMs: sentencePauseMs ?? this.sentencePauseMs,
      usesWhiteCane: usesWhiteCane ?? this.usesWhiteCane,
      usesAssistiveDevices:
          usesAssistiveDevices ?? this.usesAssistiveDevices,
      communicationPreference:
          communicationPreference ?? this.communicationPreference,
      consentSharePreciseLocationOnSos: consentSharePreciseLocationOnSos ??
          this.consentSharePreciseLocationOnSos,
      consentNotifyTrustedContacts:
          consentNotifyTrustedContacts ?? this.consentNotifyTrustedContacts,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'tts_rate': ttsRate,
      'tts_enabled': ttsEnabled,
      'haptic_enabled': hapticEnabled,
      'voice_input_enabled': voiceInputEnabled,
      'sentence_pause_ms': sentencePauseMs,
      'uses_white_cane': usesWhiteCane,
      'uses_assistive_devices': usesAssistiveDevices,
      'communication_preference': communicationPreference,
      'consent_share_precise_location_on_sos':
          consentSharePreciseLocationOnSos,
      'consent_notify_trusted_contacts': consentNotifyTrustedContacts,
    };
  }
}

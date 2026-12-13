enum VoiceStage { idle, listening, processing, speaking, error }

class VoiceAssistantState {
  const VoiceAssistantState({
    this.stage = VoiceStage.idle,
    this.lastTranscript = '',
    this.lastResponse = '',
    this.ready = false,
    this.roleConfirmed = false,
  });

  final VoiceStage stage;
  final String lastTranscript;
  final String lastResponse;
  final bool ready;
  final bool roleConfirmed;

  VoiceAssistantState copyWith({
    VoiceStage? stage,
    String? lastTranscript,
    String? lastResponse,
    bool? ready,
    bool? roleConfirmed,
  }) {
    return VoiceAssistantState(
      stage: stage ?? this.stage,
      lastTranscript: lastTranscript ?? this.lastTranscript,
      lastResponse: lastResponse ?? this.lastResponse,
      ready: ready ?? this.ready,
      roleConfirmed: roleConfirmed ?? this.roleConfirmed,
    );
  }
}

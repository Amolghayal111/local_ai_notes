/// Stage of the push-to-talk dictation flow.
enum VoicePhase { idle, recording, transcribing, review }

/// One-shot user-facing notices. They carry no transcript or audio content.
enum VoiceNotice {
  noModel,
  permissionDenied,
  micError,
  tooShort,
  noSpeech,
  transcriptionFailed,
  modelUnavailable,
  modelDamaged,
}

/// State for push-to-talk dictation and transcript review.
class VoiceSessionState {
  const VoiceSessionState({
    this.phase = VoicePhase.idle,
    this.durationMs = 0,
    this.progress = 0,
    this.transcript,
    this.transcriptRevision = 0,
    this.notice,
    this.noticeRevision = 0,
  });

  final VoicePhase phase;

  /// Recorded audio duration in milliseconds.
  final int durationMs;

  /// Native transcription progress from 0 to 100.
  final int progress;

  /// Latest completed transcript, or `null` when none is under review.
  final String? transcript;

  /// Monotonic counter incremented on every completed transcript.
  final int transcriptRevision;

  /// Latest notice, cleared when a new recording begins or on discard.
  final VoiceNotice? notice;

  /// Monotonic counter incremented on every emitted notice.
  final int noticeRevision;

  bool get isRecording => phase == VoicePhase.recording;

  bool get isTranscribing => phase == VoicePhase.transcribing;

  bool get isReviewing => phase == VoicePhase.review;

  VoiceSessionState copyWith({
    VoicePhase? phase,
    int? durationMs,
    int? progress,
    String? transcript,
    int? transcriptRevision,
    VoiceNotice? notice,
    int? noticeRevision,
  }) {
    return VoiceSessionState(
      phase: phase ?? this.phase,
      durationMs: durationMs ?? this.durationMs,
      progress: progress ?? this.progress,
      transcript: transcript ?? this.transcript,
      transcriptRevision: transcriptRevision ?? this.transcriptRevision,
      notice: notice ?? this.notice,
      noticeRevision: noticeRevision ?? this.noticeRevision,
    );
  }
}

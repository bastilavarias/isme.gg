/// Bounded recovery policy. No network/provider discovery is performed here.
enum PlaybackFault { transient, incompatible, internal, unknown, rejectedCandidate }

class PlaybackFailure implements Exception {
  final PlaybackFault kind;
  final String message;
  const PlaybackFailure(this.kind, this.message);
  @override
  String toString() => message;
}

PlaybackFault classifyPlaybackError(Object error) {
  if (error is PlaybackFailure) return error.kind;
  final text = error.toString().toLowerCase();
  if (text.contains('401') || text.contains('403') || text.contains('416') || text.contains('410') ||
      text.contains('unauthorized') || text.contains('forbidden') ||
      text.contains('invalid engine endpoint') || text.contains('invalid engine connection') ||
      text.contains('invalid stream') || text.contains('engine disconnected') ||
      text.contains('engine closed') || text.contains('native engine request failed') ||
      text.contains('invalid playback origin') || text.contains('invalid media endpoint') ||
      text.contains('playback identity mismatch') || text.contains('episode identity mismatch') ||
      text.contains('playback session mismatch') || text.contains('playback candidate identity mismatch') ||
      text.contains('playback source selection unavailable') || text.contains('media has not been released') ||
      text.contains('movie release year mismatch') || text.contains('movie identity unverified') ||
      text.contains('movie file index unavailable') || text.contains('movie file could not be identified unambiguously') ||
      text.contains('missing playback generation') || text.contains('invalid playback source key') ||
      text.contains('movie file identity unverified') || text.contains('movie metadata identity mismatch') ||
      text.contains('movie runtime mismatch') || text.contains('video duration unavailable') ||
      text.contains('media range response invalid') || text.contains('media range response too long') ||
      text.contains('native direct unavailable') || text.contains('cleartext') ||
      text.contains('permission denied') || text.contains('unsafe torrent') ||
      text.contains('no space left') || text.contains('cache limit') ||
      text.contains('not enough free device storage')) {
    return PlaybackFault.internal;
  }
  // A timed-out initialization/seek is not proof of unsupported hardware.
  if (text.contains('timeout') || text.contains('timed out') || text.contains('deadline')) {
    return PlaybackFault.transient;
  }
  if (text.contains('decoder') || text.contains('unsupported') ||
      text.contains('mediacodecvideorenderer') || text.contains('no_exceeds_capabilities') ||
      text.contains('unrecognizedinputformat') || text.contains('no playable video')) {
    return PlaybackFault.incompatible;
  }
  if (text.contains('timeout') || text.contains('timed out') ||
      text.contains('deadline') || text.contains('socket') ||
      text.contains('connection') || text.contains('buffer') ||
      text.contains('truncated') || text.contains('409') || text.contains('503')) {
    return PlaybackFault.transient;
  }
  // "Source error" alone does not identify the root cause.
  return PlaybackFault.unknown;
}

String? runtimeFailureMessage(Object error) {
  final text=error.toString().toLowerCase();
  if(error is PlaybackFailure&&error.kind==PlaybackFault.rejectedCandidate){
    return text.contains('movie runtime mismatch')
        ?'No duration-compatible video could be opened within the current playback attempts. The incorrect-duration video was blocked.'
        :'Unable to verify this video. No compatible source was opened within the playback attempts. Choose another source.';
  }
  if(text.contains('movie runtime mismatch'))return 'This video does not match the expected movie duration. Choose another source.';
  if(text.contains('video duration unavailable'))return 'Unable to verify the video duration. Choose another source.';
  return null;
}

/// A generic decoder error is not evidence of a data timeout by itself.
/// Only recent, same-session native evidence can clarify an unknown fault.
PlaybackFault classifyWithNativeTimeout(Object error, int? timeoutAgeMs){
  final fault=classifyPlaybackError(error);
  if(fault==PlaybackFault.unknown&&timeoutAgeMs!=null&&timeoutAgeMs>=0&&timeoutAgeMs<=10000){
    return PlaybackFault.transient;
  }
  return fault;
}

/// Keep known diagnostic reasons, not arbitrary exception strings (which may
/// include credentials, paths, media titles, hashes or provider endpoints).
String safePlaybackDetail(Object error) {
  final text=error.toString().toLowerCase();
  const reasons=[
    'native direct unavailable', 'direct descriptor unavailable',
    'native cinema video output error',
    'video exceeds 7 gib device cache limit',
    'video exceeds 3 gib device cache limit',
    'not enough free device storage for playback',
    'no space left', 'unsafe torrent file path',
    'episode file index unavailable', 'episode file could not be identified unambiguously', 'episode identity mismatch',
    'movie file index unavailable', 'movie file could not be identified unambiguously', 'movie release year mismatch', 'movie identity unverified', 'movie file identity unverified',
    'no playable video file found', 'no matching torrent sources found',
    'source index unavailable', 'this title has no supported media id',
    'could not create private cache', 'previous playback cache cleanup failed',
    'unsupported media id', 'missing playback generation', 'invalid playback source key',
    'media validation failed', 'could not open media', 'invalid magnet uri',
    'media readiness deadline exceeded', 'media data deadline exceeded',
    'torrent data is missing on disk', 'invalid media endpoint',
    'invalid playback origin', 'playback identity mismatch', 'playback session mismatch',
    'playback candidate identity mismatch', 'playback source selection unavailable',
    'media has not been released', 'movie runtime mismatch', 'video duration unavailable', 'movie metadata identity mismatch', 'media range response invalid',
    'media range response truncated', 'media range response too long',
    'playback stalled', 'permission denied', 'cleartext',
    'no_exceeds_capabilities', 'mediacodecvideorenderer',
    'unsupported decoder', 'unrecognizedinputformat', 'source error',
    'decoder', 'timeout', 'timed out', 'connection', 'socket',
  ];
  for(final reason in reasons){
    if(text.contains(reason))return reason;
  }
  final http=RegExp(r'\bhttp\s+([1-5]\d\d)\b').firstMatch(text);
  if(http!=null)return 'HTTP ${http.group(1)}';
  return 'Unrecognized error (details withheld)';
}

class RecoveryBudget {
  // A deterministic decoder rejection has already released its decoder.
  // Backoff is useful for transient failures, not a confirmed mismatch.
  static Duration transitionDelay(PlaybackFault fault) => fault==PlaybackFault.rejectedCandidate
      ? Duration.zero : const Duration(milliseconds:500);
  static const maxAttempts = 3;
  static const maxTotalAttempts = maxAttempts + 1; // One decoder compatibility retry.
  final Map<int, int> _attempts = {};
  int total = 0;
  int sourceAttempts = 0;
  void reset() { _attempts.clear(); total = 0; sourceAttempts = 0; }
  void record(int index, {bool decoderRetry = false}) {
    total++;
    if (decoderRetry) return;
    sourceAttempts++;
    _attempts[index] = (_attempts[index] ?? 0) + 1;
  }
  bool get exhausted => sourceAttempts >= maxAttempts || total >= maxTotalAttempts;
  /// Storage metadata rejection is source-specific. Native storage checks
  /// remain authoritative; provider size hints only rank alternate candidates.
  int? nextForStorage({required int current, required int availableBytes,
      required Iterable<Map<String,dynamic>> candidates, required bool manualSource}) {
    if (manualSource || exhausted || availableBytes <= 0) return null;
    for (final candidate in candidates) {
      final index=candidate['index'], bytes=candidate['bytes'];
      if (index is int && index >= 0 && index != current && !_attempts.containsKey(index) &&
          bytes is num && bytes > 0 && bytes <= availableBytes) return index;
    }
    return null;
  }
  int? next({required int current, required PlaybackFault fault,
      required Iterable<int> candidates, required bool manualSource}) {
    if (exhausted || fault == PlaybackFault.internal) return null;
    // Prefer an untried eligible candidate over spending the budget on the same failure.
    // Explicitly selected media never switches automatically. A verified
    // rejectedCandidate is eligible only for a different, untried candidate.
    if (!manualSource) {
      for (final candidate in candidates) {
        if (candidate >= 0 && candidate != current && !_attempts.containsKey(candidate)) return candidate;
      }
    }
    if (fault == PlaybackFault.transient && (_attempts[current] ?? 0) < 2) return current;
    return null;
  }
}

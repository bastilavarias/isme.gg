import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/playback_recovery.dart';

void main() {
  test('deterministic rejection has no artificial backoff; other faults retain delay', () {
    expect(RecoveryBudget.transitionDelay(PlaybackFault.rejectedCandidate), Duration.zero);
    for(final fault in [PlaybackFault.transient,PlaybackFault.incompatible,PlaybackFault.unknown,PlaybackFault.internal]){
      expect(RecoveryBudget.transitionDelay(fault),const Duration(milliseconds:500));
    }
  });
  test('transient failure prefers untried candidates and stops at budget', () {
    final budget = RecoveryBudget()..record(0);
    int? next(int current) => budget.next(current: current, fault: PlaybackFault.transient,
        candidates: [0, 1, 2], manualSource: false);
    expect(next(0), 1);
    budget.record(1);
    expect(next(1), 2);
    budget.record(2);
    expect(next(2), isNull);
    budget.reset();
    expect(budget.total, 0);
    expect(budget.sourceAttempts, 0);
  });

  test('single candidate can retry once without looping', () {
    final budget = RecoveryBudget()..record(0);
    int? next() => budget.next(current: 0, fault: PlaybackFault.transient,
        candidates: [0], manualSource: false);
    expect(next(), 0);
    budget.record(0);
    expect(next(), isNull);
  });

  test('compatibility retry leaves source budget intact', () {
    final budget = RecoveryBudget()..record(0)..record(0, decoderRetry: true);
    expect(budget.sourceAttempts, 1);
    expect(budget.total, 2);
    expect(budget.next(current: 0, fault: PlaybackFault.incompatible,
        candidates: [0, 1, 2], manualSource: false), 1);
    budget.record(1);
    expect(budget.next(current: 1, fault: PlaybackFault.transient,
        candidates: [0, 1, 2], manualSource: false), 2);
    budget.record(2);
    expect(budget.exhausted, isTrue);
    expect(budget.total, RecoveryBudget.maxTotalAttempts);
  });

  test('incompatible source skips used sources without retrying it', () {
    final budget = RecoveryBudget()..record(1);
    expect(budget.next(current: 1, fault: PlaybackFault.incompatible,
        candidates: [1, 4, 7], manualSource: false), 4);
  });

  test('internal faults stop and manually supplied sources never switch', () {
    final budget = RecoveryBudget()..record(0);
    expect(budget.next(current: 0, fault: PlaybackFault.internal,
        candidates: [0, 1], manualSource: false), isNull);
    expect(budget.next(current: 0, fault: PlaybackFault.incompatible,
        candidates: [0, 1], manualSource: true), isNull);
    expect(budget.next(current: 0, fault: PlaybackFault.transient,
        candidates: [0, 1], manualSource: true), 0);
  });

  test('diagnostic reasons retain known failures without leaking raw data', () {
    expect(safePlaybackDetail('Bad state: Video exceeds 3 GiB device cache limit'),
      'video exceeds 3 gib device cache limit');
    expect(safePlaybackDetail('Bad state: Video exceeds 7 GiB device cache limit'),
      'video exceeds 7 gib device cache limit');
    expect(safePlaybackDetail('Not enough free device storage for playback'),
      'not enough free device storage for playback');
    expect(safePlaybackDetail('HTTP 403 https://example.com/private?token=secret'),'HTTP 403');
    expect(safePlaybackDetail('unknown https://example.com/private?token=secret'),
      'Unrecognized error (details withheld)');
    expect(safePlaybackDetail('Previous playback cache cleanup failed /private/path'),
      'previous playback cache cleanup failed');
    expect(safePlaybackDetail('Missing playback generation https://example.com/private?token=secret'),
      'missing playback generation');
    expect(safePlaybackDetail('Unsupported media ID imdb:tt1234567'), 'unsupported media id');
  });
  test('only recent native timeout evidence clarifies unknown errors', () {
    expect(classifyWithNativeTimeout('Source error', 500), PlaybackFault.transient);
    expect(classifyWithNativeTimeout('Source error', -1), PlaybackFault.unknown);
    expect(classifyWithNativeTimeout('Source error', null), PlaybackFault.unknown);
    expect(classifyWithNativeTimeout('Source error', 10001), PlaybackFault.unknown);
    expect(classifyWithNativeTimeout('HTTP 403', 500), PlaybackFault.internal);
    expect(classifyWithNativeTimeout('unsupported decoder', 500), PlaybackFault.incompatible);
  });
  test('classifies known errors without guessing unknown causes', () {
    expect(classifyPlaybackError('HTTP 403'), PlaybackFault.internal);
    expect(classifyPlaybackError('Not enough free device storage for playback'), PlaybackFault.internal);
    expect(classifyPlaybackError('unsupported decoder'), PlaybackFault.incompatible);
    expect(classifyPlaybackError('TimeoutException: decoder initialization'), PlaybackFault.transient);
    expect(classifyPlaybackError('PlatformException(VideoError, MediaCodecVideoRenderer error)'), PlaybackFault.incompatible);
    expect(classifyPlaybackError('format_supported=NO_EXCEEDS_CAPABILITIES'), PlaybackFault.incompatible);
    expect(safePlaybackDetail('MediaCodecVideoRenderer error https://example.com/private'), 'mediacodecvideorenderer');
    expect(classifyPlaybackError('Media range response truncated'), PlaybackFault.transient);
    expect(classifyPlaybackError('Source error'), PlaybackFault.unknown);
    for (final reason in ['Playback identity mismatch','Episode identity mismatch',
      'Invalid media endpoint','Media range response invalid','Media range response too long',
      'Invalid stream','Invalid engine endpoint','Engine disconnected','HTTP 401','Forbidden']) {
      expect(classifyPlaybackError(reason), PlaybackFault.internal);
    }
  });
}

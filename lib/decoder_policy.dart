import 'playback_recovery.dart';

/// Native Cinema is the default. One same-source compatibility retry per session,
/// without changing the persisted preference or exceeding the recovery budget.
class DecoderPolicy {
  bool _native=false;
  bool get native=>_native;
  void reset(String preference){_native=preference=='cinema';}
  bool fallback({required PlaybackFault fault,required bool decoderStage,
      required int attempts}){
    if(!_native||!decoderStage||fault==PlaybackFault.internal||
      attempts>=RecoveryBudget.maxTotalAttempts)return false;
    _native=false;return true;
  }
}

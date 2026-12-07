import 'playback_recovery.dart';

/// Native Cinema is the default. One same-source compatibility retry per session,
/// without changing the persisted preference or exceeding the recovery budget.
class DecoderPolicy {
  bool _native=false;
  bool get native=>_native;
  bool compatibilityFallbackPending=false;
  void reset(String preference,{bool emulator=false,bool compatibilityPreferred=false,bool explicitCinema=false}){
    _native=preference=='cinema'&&(explicitCinema||(!emulator&&!compatibilityPreferred));
    compatibilityFallbackPending=false;
  }
  /// Only remember a decoder incompatibility after the alternative actually
  /// plays. A slow network alone must not bias later titles.
  bool confirmCompatibilityPlayback(){
    final confirmed=!_native&&compatibilityFallbackPending;
    compatibilityFallbackPending=false;
    return confirmed;
  }
  bool fallback({required PlaybackFault fault,required bool decoderStage,
      required int attempts,bool remember=true}){
    if(!_native||!decoderStage||fault==PlaybackFault.internal||
      attempts>=RecoveryBudget.maxTotalAttempts)return false;
    _native=false;compatibilityFallbackPending=remember&&fault==PlaybackFault.incompatible;return true;
  }
}

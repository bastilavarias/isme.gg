import 'playback_recovery.dart';
import 'player_quality.dart';
import 'source_health.dart';

/// Platform-neutral playback policy. The UI, renderer, native transport, and
/// lifecycle remain adapters; both Windows and Android use this decision path.
class PlaybackCore {
  PlaybackCore({SourceHealth? health}):health=health??SourceHealth();
  final SourceHealth health;
  final recovery=RecoveryBudget();
  final progress=PlaybackProgress();
  static const recoveryWindow=Duration(minutes:4);
  static const decoderOpenTimeout=Duration(seconds:45);
  static const stallTimeout=Duration(seconds:40);

  // Identity failures are not transient network failures. Keep them out of
  // this player's selectable candidates without altering native snapshot indices.
  final _rejectedIdentityKeys=<String>{};
  bool rejectIdentity(Iterable<dynamic> rows,int index){
    final key=sourceKey(rows,index);
    if(key==null||QualityChoice(null,index,key:key).indexIn(rows)!=index)return false;
    _rejectedIdentityKeys.add(key);
    return true;
  }
  bool identityRejected(Iterable<dynamic> rows,int index){
    final key=sourceKey(rows,index);
    return key!=null&&_rejectedIdentityKeys.contains(key);
  }
  List<Map<String,dynamic>> rank(Iterable<dynamic> rows,{String? quality,bool preserveQuality=false}) =>
    health.rank(qualityCandidates(rows,quality).where((row)=>
      !identityRejected(rows,row['index'] as int)).toList(),preserveQuality:preserveQuality);
  void record(Iterable<dynamic> rows,int source,{required bool successful}) =>
    health.record(sourceKey(rows,source),successful:successful);
  int? next({required Iterable<dynamic> rows,required int current,required PlaybackFault fault,
    required bool manualSource,String? quality,bool preserveQuality=false}) {
    // Only an actual decoder mismatch tied to a quarantined candidate may
    // recover. Never reinterpret an ambiguous index or a session/ID failure.
    if(fault==PlaybackFault.rejectedCandidate&&!identityRejected(rows,current))return null;
    final candidates=rank(rows,quality:quality,preserveQuality:preserveQuality)
        .map((row)=>row['index']).whereType<int>().where((index){
          final key=sourceKey(rows,index);
          return key!=null&&QualityChoice(null,index,key:key).indexIn(rows)==index;
        });
    return recovery.next(current:current,fault:fault,manualSource:manualSource,candidates:candidates);
  }
  int? nextForStorage({required Iterable<dynamic> rows,required int current,required int availableBytes,
    required bool manualSource,String? quality,bool preserveQuality=false}) =>
    recovery.nextForStorage(current:current,availableBytes:availableBytes,manualSource:manualSource,
      candidates:rank(rows,quality:quality,preserveQuality:preserveQuality));
}

/// Credit a source only after sustained forward playback. Pauses, buffering
/// and seek-like jumps reset the sample. This does not alter recovery budgets.
class PlaybackContinuity {
  static const stableDuration=Duration(seconds:15);
  Duration _advanced=Duration.zero;
  void reset()=>_advanced=Duration.zero;
  bool observe(Duration delta,{required bool playing,required bool buffering}){
    if(!playing||buffering||delta<=Duration.zero||delta>const Duration(seconds:5)){
      reset();return false;
    }
    _advanced+=delta;
    return _advanced>=stableDuration;
  }
}

/// Common progress clock. Explicit pause, seeking, startup and completion
/// reset the watchdog without counting a stall.
class PlaybackProgress {
  DateTime lastAdvance=DateTime.now();
  Duration position=Duration.zero;
  bool hasAdvanced=false;
  void reset(Duration at,{DateTime? now}){
    position=at;lastAdvance=now??DateTime.now();hasAdvanced=false;
  }
  bool observe(Duration at,{required bool playing,DateTime? now}){
    final time=now??DateTime.now();
    final moved=at!=position;
    if(moved||!playing)lastAdvance=time;
    final first=playing&&at>position&&!hasAdvanced;
    position=at;
    if(first)hasAdvanced=true;
    return first;
  }
  Duration stalledFor({DateTime? now})=>(now??DateTime.now()).difference(lastAdvance);
}

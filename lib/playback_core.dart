import 'playback_recovery.dart';
import 'player_quality.dart';
import 'source_health.dart';
import 'media_identity.dart';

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
  // User-flagged bad rips (wrong language, cam audio, broken sync) quarantined for this session.
  final _rejectedBadSourceKeys=<String>{};
  bool rejectIdentity(Iterable<dynamic> rows,int index){
    final key=sourceKey(rows,index);
    if(key==null||QualityChoice(null,index,key:key).indexIn(rows)!=index)return false;
    _rejectedIdentityKeys.add(key);
    return true;
  }
  bool rejectBadSource(Iterable<dynamic> rows,int index){
    final key=sourceKey(rows,index);
    if(key==null||QualityChoice(null,index,key:key).indexIn(rows)!=index)return false;
    _rejectedBadSourceKeys.add(key);
    health.record(key,successful:false);
    return true;
  }
  bool badSourceRejected(Iterable<dynamic> rows,int index){
    final key=sourceKey(rows,index);
    return key!=null&&_rejectedBadSourceKeys.contains(key);
  }
  /// Quarantine the current source locally and return the next best alternative index.
  /// Prefers the requested quality bucket first, then falls back to any remaining source.
  int? switchBadSource({required Iterable<dynamic> rows,required int current,
    String? quality,bool preserveQuality=false}) {
    rejectBadSource(rows,current);
    int? firstValid(String? targetQuality){
      for(final row in rank(rows,quality:targetQuality,preserveQuality:preserveQuality)){
        final index=row['index'];
        if(index is! int||index==current)continue;
        final key=sourceKey(rows,index);
        if(key!=null&&QualityChoice(null,index,key:key).indexIn(rows)==index)return index;
      }
      return null;
    }
    return firstValid(quality)??(quality!=null?firstValid(null):null);
  }
  /// Only a native typed, candidate-local metadata failure from the matching
  /// movie session may enter recovery. Missing/ambiguous keys fail closed.
  PlaybackFailure? rejectMetadataCandidate(Map<String,dynamic> state,{
    required String mediaId,required int generation,required int index,
    required String? requestedKey,required bool manualMagnet}){
    if(manualMagnet||!RegExp(r'^imdb:tt[0-9]{7,10}$').hasMatch(mediaId)||
        !MediaIdentity.sessionFor(state,mediaId,generation)||
        !MediaIdentity.resolvedFor(state,mediaId)||
        state['status']!='error'||state['failureStage']!='metadata-validation'||
        state['failureType']!='CandidateIdentityFailure'||state['selectedSource']!=index)return null;
    final reason=state['error'];
    const reasons={'Movie file identity unverified','Movie release year mismatch',
      'Movie file index unavailable','Movie file could not be identified unambiguously'};
    final rows=state['sources'];
    if(reason is! String||!reasons.contains(reason)||rows is! List)return null;
    final key=sourceKey(rows,index);
    if(key==null||(requestedKey!=null&&key!=requestedKey)||
        (requestedKey==null&&index!=0)||!rejectIdentity(rows,index))return null;
    return PlaybackFailure(PlaybackFault.rejectedCandidate,reason);
  }
  bool identityRejected(Iterable<dynamic> rows,int index){
    final key=sourceKey(rows,index);
    return key!=null&&_rejectedIdentityKeys.contains(key);
  }
  List<Map<String,dynamic>> rank(Iterable<dynamic> rows,{String? quality,bool preserveQuality=false}) =>
    health.rank(qualityCandidates(rows,quality).where((row)=>
      !identityRejected(rows,row['index'] as int)&&
      !badSourceRejected(rows,row['index'] as int)).toList(),preserveQuality:preserveQuality);
  void record(Iterable<dynamic> rows,int source,{required bool successful}) =>
    health.record(sourceKey(rows,source),successful:successful);
  int? next({required Iterable<dynamic> rows,required int current,required PlaybackFault fault,
    required bool manualSource,String? quality,bool preserveQuality=false}) {
    // Only a verified candidate-local identity rejection tied to a quarantined key may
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

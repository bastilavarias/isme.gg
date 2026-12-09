import 'playback_recovery.dart';
import 'player_quality.dart';
import 'source_health.dart';
import 'decoder_policy.dart';

/// Platform-neutral playback policy. The UI, renderer, native transport, and
/// lifecycle remain adapters; both Windows and Android use this decision path.
class PlaybackCore {
  PlaybackCore({SourceHealth? health}):health=health??SourceHealth();
  final SourceHealth health;
  final recovery=RecoveryBudget();
  final decoderPolicy=DecoderPolicy();
  final progress=PlaybackProgress();
  static const recoveryWindow=Duration(minutes:4);
  static const decoderOpenTimeout=Duration(seconds:45);
  static const stallTimeout=Duration(seconds:40);

  List<Map<String,dynamic>> rank(Iterable<dynamic> rows,{String? quality,bool preserveQuality=false}) =>
    health.rank(qualityCandidates(rows,quality),preserveQuality:preserveQuality);
  void record(Iterable<dynamic> rows,int source,{required bool successful}) =>
    health.record(sourceKey(rows,source),successful:successful);
  int? next({required Iterable<dynamic> rows,required int current,required PlaybackFault fault,
    required bool manualSource,String? quality,bool preserveQuality=false}) =>
    recovery.next(current:current,fault:fault,manualSource:manualSource,
      candidates:rank(rows,quality:quality,preserveQuality:preserveQuality)
        .map((row)=>row['index']).whereType<int>());
  int? nextForStorage({required Iterable<dynamic> rows,required int current,required int availableBytes,
    required bool manualSource,String? quality,bool preserveQuality=false}) =>
    recovery.nextForStorage(current:current,availableBytes:availableBytes,manualSource:manualSource,
      candidates:rank(rows,quality:quality,preserveQuality:preserveQuality));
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

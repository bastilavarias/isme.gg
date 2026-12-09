import 'dart:async';
import 'package:media_kit/media_kit.dart';

/// Select a real embedded subtitle, not the decoder's "auto" placeholder.
/// English is the default; prefer full dialogue over forced/commentary tracks.
class AutomaticSubtitles {
  AutomaticSubtitles({
    required Stream<List<SubtitleTrack>> changes,
    required List<SubtitleTrack> Function() readTracks,
    required Future<void> Function(SubtitleTrack) selectTrack,
  }):_readTracks=readTracks,_selectTrack=selectTrack{
    _subscription=changes.listen((_)=>_schedule());
  }

  factory AutomaticSubtitles.forPlayer(Player player)=>AutomaticSubtitles(
    changes:player.stream.tracks.map((tracks)=>tracks.subtitle),
    readTracks:()=>player.state.tracks.subtitle,
    selectTrack:player.setSubtitleTrack,
  );

  final List<SubtitleTrack> Function() _readTracks;
  final Future<void> Function(SubtitleTrack) _selectTrack;
  late final StreamSubscription<List<SubtitleTrack>> _subscription;
  Future<void> _tail=Future.value();
  Timer? _debounce;
  int _generation=0;
  bool _active=false,_automatic=true,_disposed=false;
  String _language='auto';
  String? _appliedId;
  bool get isAutomatic=>_active&&_automatic&&_language!='off';
  bool hasPreferredTrack(String language){
    if(language=='off')return false;
    final target=choose(_readTracks(),language:language);
    return target!=null&&_score(target,language)==130;
  }

  static String normalize(String? language){
    final value=(language??'').trim().toLowerCase().split(RegExp('[-_]')).first;
    if(const ['en','eng','english'].contains(value))return 'eng';
    if(const ['fil','tgl','tl','tagalog','filipino'].contains(value))return 'fil';
    return value;
  }
  static String languageOf(SubtitleTrack track){
    final language=normalize(track.language);
    if(language.isNotEmpty&&language!='und'&&language!='unknown')return language;
    final title=(track.title??'').toLowerCase();
    if(RegExp(r'\b(english|eng)\b').hasMatch(title))return 'eng';
    if(RegExp(r'\b(filipino|tagalog|fil|tgl)\b').hasMatch(title))return 'fil';
    return language;
  }
  static int _score(SubtitleTrack t,String language){
    final lang=languageOf(t),preferred=language=='auto'?'eng':normalize(language);
    final title=(t.title??'').toLowerCase();
    final limited=RegExp(r'\b(forced|commentary|signs|songs|karaoke)\b').hasMatch(title);
    return (limited?0:100)+(lang==preferred?30:lang=='eng'?20:0);
  }
  static SubtitleTrack? choose(List<SubtitleTrack> tracks,{String language='auto'}){
    if(language=='off')return SubtitleTrack.no();
    SubtitleTrack? best;
    var bestScore=-1;
    for(final t in tracks){
      if(t.id=='auto'||t.id=='no'||t.id.isEmpty)continue;
      final score=_score(t,language);
      if(score>bestScore){best=t;bestScore=score;}
    }
    return best;
  }

  // Called only after opening a new media item. Track events can arrive after
  // open() returns; never delay video startup waiting for them.
  void start({String language='auto'}){
    if(_disposed)return;
    _generation++;
    _active=true;_automatic=true;_language=language;_appliedId=null;
    _schedule();
  }
  void _schedule(){
    if(!_active||!_automatic||_disposed)return;
    _debounce?.cancel();
    _debounce=Timer(const Duration(milliseconds:120),(){
      final generation=_generation;
      unawaited(_enqueue(generation,()async{
        if(!_active||!_automatic)return;
        final target=choose(_readTracks(),language:_language);
        if(target==null||target.id==_appliedId)return;
        await _selectTrack(target);
        if(generation==_generation)_appliedId=target.id;
      }).catchError((Object _,StackTrace __){}));
    });
  }
  Future<void> _enqueue(int generation,Future<void> Function() action){
    final task=_tail.then((_)async{
      if(!_disposed&&generation==_generation)await action();
    });
    _tail=task.then<void>((_){},onError:(Object _,StackTrace __){});
    return task;
  }
  Future<void> select(String id)async{
    if(!_active||_disposed)return;
    _debounce?.cancel();
    final generation=++_generation;
    _appliedId=null;
    _automatic=id=='auto';
    if(_automatic){
      // Explicit Automatic means re-enable subtitles even if the saved
      // preference was Off. It does not overwrite the saved preference.
      if(_language=='off')_language='auto';
      _schedule();return;
    }
    await _enqueue(generation,()async{
      final target=id=='no'?SubtitleTrack.no():
        _readTracks().where((t)=>t.id==id).firstOrNull;
      if(target==null)throw StateError('Subtitle track no longer available');
      await _selectTrack(target);
    });
  }
  /// Attach validated external text through the same serialized selection path.
  /// Prevent subsequent embedded-track discovery from overriding this choice.
  Future<void> selectExternal(SubtitleTrack track)async{
    if(!_active||_disposed)throw StateError('Playback is not active');
    _debounce?.cancel();
    final generation=++_generation;
    final wasAutomatic=_automatic;
    _automatic=false;_appliedId=null;
    try{await _enqueue(generation,()=>_selectTrack(track));}
    catch(_){
      if(generation==_generation&&wasAutomatic){_automatic=true;_schedule();}
      rethrow;
    }
  }
  /// Disarm synchronously and drain in-flight commands before reopening media.
  Future<void> stop(){
    _generation++;
    _active=false;_debounce?.cancel();_appliedId=null;
    return _tail;
  }
  Future<void> dispose()async{
    _disposed=true;
    final drained=stop();
    await _subscription.cancel();
    await drained;
  }
}

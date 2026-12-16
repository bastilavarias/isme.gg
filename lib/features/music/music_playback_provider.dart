import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'music_queue.dart';

enum MusicPhase {loading,ready,playing,paused,buffering,ended,error,suspended}

class MusicPlaybackEvent {
  final MusicPhase phase;
  final Duration? position,duration;
  final String? error;
  const MusicPlaybackEvent(this.phase,{this.position,this.duration,this.error});
}

/// Provider-specific playback port. The queue never extracts media URLs.
abstract interface class MusicPlayerPort {
  Stream<MusicPlaybackEvent> get events;
  Future<void> prepare(String id,{bool autoplay=false});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> close();
}

typedef MusicPlayerFactory = MusicPlayerPort Function();

final musicPlayerFactoryProvider = Provider<MusicPlayerFactory>((ref) {
  throw StateError('Music playback requires a route-scoped player factory');
},dependencies:const []);

final musicPlaybackProvider = Provider.autoDispose.family<MusicPlaybackSession,MusicQueue>((ref,queue) {
  final session=MusicPlaybackSession(queue,ref.watch(musicPlayerFactoryProvider));
  ref.onDispose(session.dispose);
  return session;
},dependencies:[musicPlayerFactoryProvider]);

/// One player at a time; generation invalidation happens before any async teardown.
class MusicPlaybackSession extends ChangeNotifier {
  final MusicQueue queue;
  final MusicPlayerFactory _factory;
  late final List<MusicTrack> _tracks=List.of(queue.tracks);
  List<MusicTrack> get tracks=>List.unmodifiable(_tracks);
  bool repeat=false,shuffle=false;
  int index;
  int _generation=0;
  bool _disposed=false,_visible=true,_played=false,_ended=false;
  Future<void> _retirement=Future.value();
  StreamSubscription<MusicPlaybackEvent>? _events;
  Timer? _deadline;
  MusicPlayerPort? player;
  MusicPhase phase=MusicPhase.loading;
  Duration position=Duration.zero,duration=Duration.zero;
  String? error;

  MusicPlaybackSession(this.queue,this._factory):index=queue.selected;
  MusicTrack get track=>_tracks[index];
  bool get canPrevious=>index>0;
  bool get canNext=>index+1<_tracks.length;
  void toggleRepeat(){repeat=!repeat;_emit();}
  void toggleShuffle(){
    shuffle=!shuffle;
    final prefix=_tracks.take(index+1).toList();
    final upcoming=_tracks.skip(index+1).toList();
    if(shuffle){upcoming.shuffle();}
    else{final order={for(var i=0;i<queue.tracks.length;i++)queue.tracks[i].id:i};upcoming.sort((a,b)=>(order[a.id]??999).compareTo(order[b.id]??999));}
    _tracks..clear()..addAll(prefix)..addAll(upcoming);_emit();
  }
  void reorderUpcoming(int oldIndex,int newIndex){
    final count=_tracks.length-index-1;
    if(oldIndex<0||oldIndex>=count||newIndex<0||newIndex>count)return;
    if(newIndex>oldIndex)newIndex--;
    final item=_tracks.removeAt(index+1+oldIndex);
    _tracks.insert(index+1+newIndex,item);_emit();
  }
  void removeUpcoming(int offset){
    if(offset<0||index+1+offset>=_tracks.length)return;
    _tracks.removeAt(index+1+offset);_emit();
  }
  void clearUpcoming(){_tracks.removeRange(index+1,_tracks.length);_emit();}
  bool get canControl=>player!=null && _visible &&
      const [MusicPhase.ready,MusicPhase.playing,MusicPhase.paused,MusicPhase.buffering,MusicPhase.ended].contains(phase);

  bool _current(int token,MusicPlayerPort port)=>!_disposed&&_visible&&token==_generation&&identical(player,port);
  void _emit(){if(!_disposed)notifyListeners();}
  Future<void> _retire() {
    _deadline?.cancel();
    final sub=_events, old=player;
    _events=null;player=null;
    _retirement=_retirement.then((_) async {
      try{await sub?.cancel();}catch(_){}
      try{await old?.close();}catch(_){}
    });
    return _retirement;
  }

  void preview(int next){
    if(_disposed||next<0||next>=_tracks.length)return;
    _generation++;unawaited(_retire());_visible=true;
    index=next;phase=MusicPhase.ready;position=Duration.zero;duration=Duration.zero;
    error=null;_played=false;_ended=false;_emit();
  }
  Future<void> start()=>select(index);
  Future<void> select(int next,{bool autoplay=false}) async {
    if(_disposed || !_visible || next<0 || next>=_tracks.length) return;
    final token=++_generation;
    final retired=_retire();
    index=next;phase=MusicPhase.loading;position=Duration.zero;duration=Duration.zero;
    error=null;_played=false;_ended=false;_emit();
    await retired;
    if(_disposed||!_visible||token!=_generation)return;
    try {
      final port=_factory();
      player=port;
      _events=port.events.listen((event)=>_receive(token,port,event),
        onError:(Object _) => _failure(token,port,'Player connection failed. Check your connection and retry.'));
      _deadline=Timer(const Duration(seconds:35),()=>_failure(token,port,'YouTube did not load. Check your connection and retry.'));
      _emit();
      await port.prepare(track.id,autoplay:autoplay);
    } catch (_) {
      if(!_disposed&&_visible&&token==_generation){
        _deadline?.cancel();phase=MusicPhase.error;
        error='Could not initialize YouTube. Check your connection and retry.';_emit();
      }
    }
  }

  void _failure(int token,MusicPlayerPort port,String message){
    if(!_current(token,port))return;
    _deadline?.cancel();phase=MusicPhase.error;error=message;_emit();
  }
  void _receive(int token,MusicPlayerPort port,MusicPlaybackEvent event){
    if(!_current(token,port)||phase==MusicPhase.error)return;
    if(event.position!=null)position=event.position!;
    if(event.duration!=null&&event.duration!>Duration.zero)duration=event.duration!;
    if(event.phase!=MusicPhase.loading&&event.phase!=MusicPhase.buffering)_deadline?.cancel();
    phase=event.phase;error=event.error;
    if(phase==MusicPhase.playing)_played=true;
    if(phase==MusicPhase.ended&&_played&&!_ended){
      _ended=true;
      _emit();
      // Advance exactly once; the official player may require another tap.
      if(repeat)unawaited(select(index,autoplay:true));
      else if(queue.autoplay&&canNext)unawaited(select(index+1,autoplay:true));
      return;
    }
    _emit();
  }

  Future<void> _command(Future<void> Function(MusicPlayerPort) fn) async {
    final p=player, token=_generation;
    if(p==null||!canControl)return;
    try{await fn(p);}catch(_){_failure(token,p,'Playback command failed. Retry or choose another track.');}
  }
  Future<void> toggle()=>_command((p)=>phase==MusicPhase.playing?p.pause():p.play());
  Future<void> seek(Duration value)=>_command((p)=>p.seek(value<Duration.zero?Duration.zero:value>duration?duration:value));
  Future<void> previous()=>select(index-1);
  Future<void> next()=>select(index+1);
  Future<void> retry()=>select(index);

  /// Leaving the visible route or foreground destroys the player. Resume needs a tap.
  void suspend({bool notify=true}){
    if(_disposed||!_visible)return;
    _visible=false;_generation++;
    unawaited(_retire());phase=MusicPhase.suspended;error=null;if(notify)_emit();
  }
  Future<void> resume({int? at,bool autoplay=false}) async {
    if(_disposed)return;
    _visible=true;
    await select(at??index,autoplay:autoplay);
  }

  @override void dispose(){
    if(_disposed)return;
    _disposed=true;_generation++;unawaited(_retire());super.dispose();
  }
}

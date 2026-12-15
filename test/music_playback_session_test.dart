import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/features/music/music_queue.dart';
import 'package:ismegg/features/music/music_playback_provider.dart';

class FakeMusicPlayer implements MusicPlayerPort {
  final stream=StreamController<MusicPlaybackEvent>.broadcast(sync:true);
  final commands=<String>[];
  bool closed=false;
  Completer<void>? closing;
  @override Stream<MusicPlaybackEvent> get events=>stream.stream;
  @override Future<void> prepare(String id,{bool autoplay=false}) async {commands.add('prepare:$id:$autoplay');emit(MusicPhase.ready);}
  @override Future<void> play() async {commands.add('play');emit(MusicPhase.playing);}
  @override Future<void> pause() async {commands.add('pause');emit(MusicPhase.paused);}
  @override Future<void> seek(Duration position) async {commands.add('seek:${position.inSeconds}');}
  @override Future<void> close() async {if(closed)return;closed=true;await closing?.future;await stream.close();}
  void emit(MusicPhase phase,{Duration? position,Duration? duration,String? error})=>stream.add(MusicPlaybackEvent(phase,position:position,duration:duration,error:error));
}
const a='M7lc1UVf-VE',b='dQw4w9WgXcQ',c='9bZkp7q19f0';
MusicQueue queue()=>MusicQueue(const [MusicTrack(a,'First'),MusicTrack(b,'Second'),MusicTrack(c,'Third')],0);
Future<void> flush()=>Future<void>.delayed(Duration.zero);

void main(){
  test('upcoming queue edits preserve the current track and ordering',()async{
    final ports=<FakeMusicPlayer>[];
    final s=MusicPlaybackSession(queue(),(){final p=FakeMusicPlayer();ports.add(p);return p;});
    addTearDown(s.dispose);
    await s.start();
    s.reorderUpcoming(0,2);
    expect(s.tracks.map((t)=>t.id),[a,c,b]);
    expect(s.track.id,a);
    s.removeUpcoming(0);
    expect(s.tracks.map((t)=>t.id),[a,b]);
    s.clearUpcoming();
    expect(s.canNext,isFalse);expect(s.track.id,a);
  });
  test('autoplay setting is honored and repeat reloads the current track',()async{
    final ports=<FakeMusicPlayer>[];
    final s=MusicPlaybackSession(MusicQueue(queue().tracks,0,autoplay:false),(){final p=FakeMusicPlayer();ports.add(p);return p;});
    addTearDown(s.dispose);
    await s.start();
    await s.toggle();ports.first.emit(MusicPhase.ended);
    await flush();expect(s.index,0);expect(ports.length,1);
    s.toggleRepeat();await s.retry();await s.toggle();ports.last.emit(MusicPhase.ended);
    await flush();expect(s.index,0);expect(ports.last.commands.single,'prepare:$a:true');
  });
  test('controls, time state, completion advances once with autoplay',()async{
    final ports=<FakeMusicPlayer>[];
    final s=MusicPlaybackSession(queue(),(){final p=FakeMusicPlayer();ports.add(p);return p;});
    addTearDown(s.dispose);
    await s.start();
    final first=ports.single;
    expect(s.phase,MusicPhase.ready);
    await s.toggle();
    first.emit(MusicPhase.playing,position:const Duration(seconds:8),duration:const Duration(seconds:20));
    expect(s.position.inSeconds,8);expect(s.duration.inSeconds,20);
    await s.seek(const Duration(seconds:30));expect(first.commands.last,'seek:20');
    await s.toggle();expect(s.phase,MusicPhase.paused);
    await s.toggle();
    first.emit(MusicPhase.ended);
    first.emit(MusicPhase.ended);
    await flush();
    expect(s.index,1);expect(ports.length,2);expect(first.closed,isTrue);
    expect(ports.last.commands.single,'prepare:$b:true');
    await s.previous();expect(s.index,0);
  });
  test('rapid selection retires previous port and ignores stale events',()async{
    final ports=<FakeMusicPlayer>[];
    final s=MusicPlaybackSession(queue(),(){final p=FakeMusicPlayer();ports.add(p);return p;});
    addTearDown(s.dispose);
    await s.start();
    final old=ports.single;old.closing=Completer<void>();
    final intermediate=s.select(1), latest=s.select(2);
    old.emit(MusicPhase.ended);
    await flush();expect(ports.length,1);
    old.closing!.complete();
    await Future.wait([intermediate,latest]);
    expect(ports.length,2);expect(s.index,2);expect(ports.last.commands.single,'prepare:$c:false');
  });
  test('unavailable track stays navigable; suspension closes playback and never auto-resumes',()async{
    final ports=<FakeMusicPlayer>[];
    final s=MusicPlaybackSession(queue(),(){final p=FakeMusicPlayer();ports.add(p);return p;});
    addTearDown(s.dispose);
    await s.start();
    ports.first.emit(MusicPhase.error,error:'Unavailable');
    expect(s.error,'Unavailable');expect(s.canControl,isFalse);
    await s.next();expect(s.index,1);
    s.suspend();
    await flush();expect(ports.last.closed,isTrue);expect(s.phase,MusicPhase.suspended);expect(s.player,isNull);
    await s.next();expect(s.index,1);
    await s.resume();expect(s.phase,MusicPhase.ready);expect(ports.last.commands.single,'prepare:$b:false');
  });
}

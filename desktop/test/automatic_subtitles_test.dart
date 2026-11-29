import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/automatic_subtitles.dart';
import 'package:media_kit/media_kit.dart';

// The controller has no widgets. Exercise its real timers and asynchronous
// command queue in a normal test, not a widget binding's simulated clock.
Future<void> waitFor(bool Function() ready,String description)async{
  final clock=Stopwatch()..start();
  while(!ready()){
    if(clock.elapsed>const Duration(seconds:3)){
      fail('Timed out waiting for $description');
    }
    await Future<void>.delayed(const Duration(milliseconds:10));
  }
}
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds:200));

void main(){
  final english=SubtitleTrack('1','English','en-US');
  final forced=SubtitleTrack('2','English forced','eng');
  final filipino=SubtitleTrack('3','Tagalog','tgl');
  final japanese=SubtitleTrack('4','Japanese','jpn');
  test('selects a real full subtitle with language preference and fallback',(){
    expect(AutomaticSubtitles.choose([SubtitleTrack.auto(),SubtitleTrack.no()]),isNull);
    expect(AutomaticSubtitles.choose([forced,japanese,english])?.id,'1');
    expect(AutomaticSubtitles.choose([forced,japanese])?.id,'4');
    expect(AutomaticSubtitles.choose([english,filipino],language:'fil')?.id,'3');
    expect(AutomaticSubtitles.choose([english],language:'off')?.id,'no');
    expect(AutomaticSubtitles.choose([japanese,SubtitleTrack('5','English SDH','und')])?.id,'5');
  });
  test('late discovery, manual override, off and re-enable',()async{
    var tracks=<SubtitleTrack>[SubtitleTrack.auto(),SubtitleTrack.no()];
    final events=StreamController<List<SubtitleTrack>>.broadcast(sync:true);
    final applied=<String>[];
    final automatic=AutomaticSubtitles(changes:events.stream,
      readTracks:()=>tracks,selectTrack:(track)async{applied.add(track.id);});
    try{
      automatic.start();
      await settle();
      expect(applied,isEmpty);
      tracks=[japanese];events.add(tracks);
      await waitFor(()=>applied.length>=1,'late Japanese track');
      expect(applied,['4']);
      tracks=[japanese,english];events.add(tracks);
      await waitFor(()=>applied.length>=2,'preferred English track');
      expect(applied,['4','1']);
      await automatic.select('no').timeout(const Duration(seconds:3));
      events.add(tracks);
      await settle();expect(applied,['4','1','no']);
      await automatic.select('auto').timeout(const Duration(seconds:3));
      await waitFor(()=>applied.length>=4,'automatic re-enable');
      expect(applied,['4','1','no','1']);
      await automatic.select('4').timeout(const Duration(seconds:3));
      tracks=[english,japanese,filipino];events.add(tracks);
      await settle();expect(applied,['4','1','no','1','4']);
      await automatic.stop().timeout(const Duration(seconds:3));
      events.add(tracks);
      await settle();expect(applied,['4','1','no','1','4']);
      automatic.start(language:'fil');
      await waitFor(()=>applied.length>=6,'Filipino preference');
      expect(applied,['4','1','no','1','4','3']);
    }finally{
      await automatic.dispose().timeout(const Duration(seconds:3));
      await events.close().timeout(const Duration(seconds:3));
    }
  },timeout:const Timeout(Duration(seconds:20)));
  test('queued automatic selection cannot override a manual choice',()async{
    final tracks=[english,japanese];
    final events=StreamController<List<SubtitleTrack>>.broadcast();
    final applied=<String>[];
    final release=Completer<void>();
    final automatic=AutomaticSubtitles(changes:events.stream,readTracks:()=>tracks,
      selectTrack:(track)async{applied.add(track.id);if(track.id=='1')await release.future;});
    try{
      automatic.start();
      await waitFor(()=>applied.isNotEmpty,'in-flight automatic selection');
      expect(applied,['1']);
      final manual=automatic.select('4');
      release.complete();
      await manual.timeout(const Duration(seconds:3));
      events.add(tracks);
      await settle();
      expect(applied,['1','4']);
    }finally{
      if(!release.isCompleted)release.complete();
      await automatic.dispose().timeout(const Duration(seconds:3));
      await events.close().timeout(const Duration(seconds:3));
    }
  },timeout:const Timeout(Duration(seconds:15)));
}

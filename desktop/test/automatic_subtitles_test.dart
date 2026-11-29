import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/automatic_subtitles.dart';
import 'package:media_kit/media_kit.dart';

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
  testWidgets('late discovery, manual override, off and re-enable',(tester)async{
    var tracks=<SubtitleTrack>[SubtitleTrack.auto(),SubtitleTrack.no()];
    final events=StreamController<List<SubtitleTrack>>.broadcast(sync:true);
    final applied=<String>[];
    final automatic=AutomaticSubtitles(changes:events.stream,
      readTracks:()=>tracks,selectTrack:(track)async{applied.add(track.id);});
    Future<void> settle()async{
      await tester.pump(const Duration(milliseconds:150));
      await tester.pump();
    }
    automatic.start();
    await settle();
    expect(applied,isEmpty);
    tracks=[japanese];events.add(tracks);
    await settle();expect(applied,['4']);
    tracks=[japanese,english];events.add(tracks);
    await settle();expect(applied,['4','1']);
    await automatic.select('no');
    events.add(tracks);
    await settle();expect(applied,['4','1','no']);
    await automatic.select('auto');
    await settle();expect(applied.last,'1');
    await automatic.select('4');
    tracks=[english,japanese,filipino];events.add(tracks);
    await settle();expect(applied.last,'4');
    await automatic.stop();
    events.add(tracks);
    await settle();expect(applied.last,'4');
    automatic.start(language:'fil');
    await settle();expect(applied.last,'3');
    await automatic.dispose();
    await events.close();
  });
  testWidgets('queued automatic selection cannot override a manual choice',(tester)async{
    final tracks=[english,japanese];
    final events=StreamController<List<SubtitleTrack>>.broadcast();
    final applied=<String>[];
    final release=Completer<void>();
    final automatic=AutomaticSubtitles(changes:events.stream,readTracks:()=>tracks,
      selectTrack:(track)async{applied.add(track.id);if(track.id=='1')await release.future;});
    automatic.start();
    await tester.pump(const Duration(milliseconds:150));
    expect(applied,['1']);
    final manual=automatic.select('4');
    release.complete();
    await manual;
    expect(applied,['1','4']);
    await automatic.dispose();
    await events.close();
  });
}

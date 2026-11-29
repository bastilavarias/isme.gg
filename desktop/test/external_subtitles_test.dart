import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:media_kit/media_kit.dart';
import 'package:ismegg_desktop/automatic_subtitles.dart';
import 'package:ismegg_desktop/external_subtitles.dart';

const sample='1\n00:00:00,500 --> 00:00:03,000\nOriginal test caption.\n';
void main(){
  test('canonical title IDs and subtitle URL restrictions',(){
    expect(ExternalSubtitleService.mediaId('imdb:tt1234567','tt1234567:2:1'),'tt1234567:2:1');
    expect(ExternalSubtitleService.mediaId('imdb:tt1234567','tt7654321:2:1'),'');
    expect(ExternalSubtitleService.allowed(Uri.parse('https://subs1.strem.io/en/download/fixture')),isTrue);
    for(final url in ['http://subs1.strem.io/en/download/fixture',
      'https://subs1.strem.io.evil.invalid/en/download/fixture',
      'https://subs1.strem.io:444/en/download/fixture','https://subs1.strem.io/other']){
      expect(ExternalSubtitleService.allowed(Uri.parse(url)),isFalse);
    }
    expect(ExternalSubtitleService.parse(sample),contains('00:00:00.500'));
    expect(()=>ExternalSubtitleService.parse('<html>Error</html>'),throwsFormatException);
  });
  test('automatic external discovery works with no embedded tracks',()async{
    final calls=<Uri>[];
    final service=ExternalSubtitleService(client:MockClient((request)async{
      calls.add(request.url);
      if(request.url.host=='opensubtitles-v3.strem.io'){
        expect(request.url.path,'/subtitles/series/tt1234567:2:1.json');
        return http.Response(jsonEncode({'subtitles':[
          {'lang':'eng','url':'https://subs1.strem.io/en/download/fixture'},
          {'lang':'eng','url':'https://evil.invalid/file'},
        ]}),200);
      }
      return http.Response(sample,200);
    }));
    final events=StreamController<List<SubtitleTrack>>.broadcast();
    final applied=Completer<SubtitleTrack>();
    final controller=AutomaticSubtitles(changes:events.stream,readTracks:()=>[],
      selectTrack:(track)async{if(!applied.isCompleted)applied.complete(track);});
    final session=ExternalSubtitleSession(service,controller);
    try{
      controller.start();
      session.start('tt1234567:2:1');
      final track=await applied.future.timeout(const Duration(seconds:2));
      await Future<void>.delayed(Duration.zero);
      expect(track.data,isTrue);
      expect(track.id,contains('Original test caption.'));
      expect(session.selected?.language,'eng');
      expect(session.tracks,hasLength(1));
      expect(calls,hasLength(2));
    }finally{
      session.dispose();await controller.dispose();await events.close();
    }
  });
  test('manual Off prevents a pending external lookup from selecting a track',()async{
    final gate=Completer<http.Response>();
    final service=ExternalSubtitleService(client:MockClient((_)=>gate.future));
    final events=StreamController<List<SubtitleTrack>>.broadcast();
    final applied=<String>[];
    final controller=AutomaticSubtitles(changes:events.stream,readTracks:()=>[],
      selectTrack:(track)async{applied.add(track.id);});
    final session=ExternalSubtitleSession(service,controller);
    try{
      controller.start();
      session.start('tt1234567');
      await session.selectEmbedded('no');
      gate.complete(http.Response(jsonEncode({'subtitles':[
        {'lang':'eng','url':'https://subs1.strem.io/en/download/fixture'},
      ]}),200));
      await session.discover();
      await Future<void>.delayed(Duration.zero);
      expect(applied,['no']);
      expect(session.selected,isNull);
      expect(session.tracks,hasLength(1));
    }finally{
      session.dispose();await controller.dispose();await events.close();
    }
  });
}

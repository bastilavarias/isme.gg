import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/subtitle_policy.dart';
import 'package:media_kit/media_kit.dart';

void main(){
  test('shared ranking deduplicates and honors language and Off',(){
    final rows=[SubtitleTrack('1','English','en'),SubtitleTrack('2','Filipino','tgl'),
      SubtitleTrack('1','Duplicate','eng')];
    List<SubtitleTrack> rank(String lang)=>SubtitlePolicy.rank<SubtitleTrack,String>(
      rows,lang,lang:(t)=>t.language,key:(t)=>t.id);
    expect(rank('fil').map((t)=>t.id),['2','1']);
    expect(rank('off'),isEmpty);
  });
  test('shared discovery retries once, but never after cancellation',()async{
    var calls=0;
    expect(await SubtitlePolicy.discover(()async{
      calls++;if(calls==1)throw StateError('temporary');return [1];
    },valid:()=>true,delay:Duration.zero),[1]);
    expect(calls,2);
    expect(await SubtitlePolicy.discover(()async{calls++;return [2];},
      valid:()=>false,delay:Duration.zero),isEmpty);
    expect(calls,2);
  });
  test('bounded external selection preserves preferred embedded track',()async{
    final attempts=<int>[];
    expect(await SubtitlePolicy.select([0,1,2,3],valid:()=>true,
      skip:(id)=>id==0,apply:(id)async{attempts.add(id);return id==2;}),isTrue);
    expect(attempts,[1,2]);
    expect(SubtitlePolicy.preferredEmbedded([SubtitleTrack('1','English Forced','eng')],'eng'),isFalse);
    expect(SubtitlePolicy.preferredEmbedded([SubtitleTrack('1','English','eng')],'eng'),isTrue);
  });
}

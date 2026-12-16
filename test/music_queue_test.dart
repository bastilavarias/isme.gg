import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/features/music/music_queue.dart';

void main(){
  const a='M7lc1UVf-VE',b='dQw4w9WgXcQ';
  test('accept video IDs and supported HTTPS watch links only',(){
    for(final input in [a,'https://music.youtube.com/watch?v=$a','https://www.youtube.com/watch?v=$a','https://youtu.be/$a']){
      expect(musicVideoId(input),a);
    }
    for(final input in ['https://youtube.com.evil.test/watch?v=$a','https://x@youtube.com/watch?v=$a','https://youtube.com/watch?v=$a&v=$b','http://youtube.com/watch?v=$a','invalid']){
      expect(musicVideoId(input),isNull);
    }
  });
  test('legacy one-track requests and labeled queue selection',(){
    final old=MusicQueue.fromMessage(jsonEncode({'action':'play','value':a}));
    expect(old.selected,0);expect(old.tracks.single.id,a);
    final next=MusicQueue.fromMessage(jsonEncode({'action':'play','value':b,'queue':[{'id':a,'label':'First'},{'id':b,'label':'Second'}]}));
    expect(next.selected,1);expect(next.tracks.last.label,'Second');
  });
  test('playlist source is bounded and legacy requests keep a default',(){
    final q=MusicQueue.fromMessage(jsonEncode({'action':'play','value':a,'source':'My playlist','queue':[{'id':a,'label':'Track'}]}));
    expect(q.source,'My playlist');
    expect(MusicQueue.fromMessage(jsonEncode({'action':'play','value':a})).source,'Music queue');
    expect(()=>MusicQueue.fromMessage(jsonEncode({'action':'play','value':a,'source':'x'*121,'queue':[{'id':a,'label':'Track'}]})),throwsFormatException);
  });
  test('reject malformed queue, duplicate IDs and missing selection',(){
    String message(Object queue)=>jsonEncode({'action':'play','value':a,'queue':queue});
    for(final queue in [[],[{'id':b,'label':'B'}],[{'id':a,'label':'A'},{'id':a,'label':'Duplicate'}],[{'id':a,'label':'x'*121}],[{'id':'invalid','label':'Invalid'}]]){
      expect(()=>MusicQueue.fromMessage(message(queue)),throwsFormatException);
    }
  });
}

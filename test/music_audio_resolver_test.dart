import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg/features/music/music_audio_resolver.dart';

const id='JoWQUVvAoYE';
const audio='https://rr1.googlevideo.com/videoplayback?itag=140';
const video='https://rr1.googlevideo.com/videoplayback?itag=18';
Map<String,dynamic> response({String status='OK',String trackId=id,List<Map<String,dynamic>>? formats})=>{
  'playabilityStatus':{'status':status},
  'videoDetails':{'videoId':trackId},
  'streamingData':{
    'formats':[{'url':video,'mimeType':'video/mp4; codecs="avc1, mp4a"','bitrate':500000}],
    'adaptiveFormats':formats??[
      {'url':video,'mimeType':'video/mp4; codecs="avc1"','bitrate':1000000},
      {'url':audio,'mimeType':'audio/mp4; codecs="mp4a.40.2"','bitrate':128000},
    ],
  },
};

void main(){
  test('only selected audio receives validation, never an unrelated video',()async{
    final seen=<Uri>[];
    final selected=selectMusicAudio(response(),id:id);
    final client=MockClient((request)async{
      seen.add(request.url);
      expect(request.method,'HEAD');
      return http.Response('',request.url.toString()==audio?200:403);
    });
    addTearDown(client.close);
    expect(await validateSelectedMusicAudio(selected,client),Uri.parse(audio));
    expect(seen,[Uri.parse(audio)]);
  });
  test('an actual selected-audio 403 is not ignored or retried',()async{
    var calls=0;
    final client=MockClient((request)async{calls++;return http.Response('',403);});
    addTearDown(client.close);
    await expectLater(validateSelectedMusicAudio(Uri.parse(audio),client),
      throwsA(isA<MusicResolutionFailure>().having((e)=>e.code,'code','AUDIO_ACCESS_DENIED')));
    expect(calls,1);
  });
  test('explicit provider denial and mismatched media never yield a URL',(){
    expect(()=>selectMusicAudio(response(status:'LOGIN_REQUIRED'),id:id),throwsA(isA<MusicResolutionFailure>()));
    expect(()=>selectMusicAudio(response(trackId:'dQw4w9WgXcQ'),id:id),throwsA(isA<MusicResolutionFailure>()));
  });
  test('rejects cipher-only, DRM and foreign-host representations',(){
    for(final item in [
      {'mimeType':'audio/mp4; codecs="mp4a"','signatureCipher':'opaque'},
      {'mimeType':'audio/mp4; codecs="mp4a"','url':audio,'drmFamilies':['widevine']},
      {'mimeType':'audio/mp4; codecs="mp4a"','url':'https://evil.test/audio'},
    ]){
      expect(()=>selectMusicAudio(response(formats:[item]),id:id),throwsA(isA<MusicResolutionFailure>()));
    }
  });
}

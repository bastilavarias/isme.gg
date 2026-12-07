import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/decoder_session.dart';

const id='imdb:tt1234567';
const ready=<String,dynamic>{
  'id':id,'imdbId':'tt1234567','status':'ready','selectedSource':2,
  'streamUrl':'/stream/video?session=14',
  'fileIdentity':'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:3:4000',
  'directUri':'content://gg.isme.tv.flutter.directmedia/instance/14',
};
void main(){
  test('only the same ready generation and verified file can be reused',(){
    final session=ReadyDecoderSession.capture(ready,id,manual:false,source:2)!;
    expect(session.matches(ready,id,manual:false,direct:true),isTrue);
    for(final change in [
      {'status':'loading'},{'id':'imdb:tt7654321'},{'imdbId':'tt7654321'},
      {'selectedSource':1},{'streamUrl':'/stream/video?session=15'},
      {'fileIdentity':'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:4:4000'},
      {'fileIdentity':'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:3:4001'},
    ]){
      expect(session.matches({...ready,...change},id,manual:false,direct:false),isFalse);
    }
    expect(ReadyDecoderSession.capture({...ready,'fileIdentity':null},id,manual:false,source:2),isNull);
    expect(ReadyDecoderSession.capture(ready,id,manual:false,source:1),isNull);
  });
  test('direct fallback additionally requires a generation-bound content URI',(){
    final session=ReadyDecoderSession.capture(ready,id,manual:false,source:2)!;
    for(final uri in [null,'http://localhost/video','content://elsewhere/instance/14',
      'content://gg.isme.tv.flutter.directmedia/instance/15']){
      final state={...ready,'directUri':uri};
      expect(session.matches(state,id,manual:false,direct:true),isFalse);
      expect(session.matches(state,id,manual:false,direct:false),isTrue);
    }
  });
}

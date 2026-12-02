import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/ace_live.dart';

void main(){
  final hash=List.filled(40,'a').join();
  final other=List.filled(40,'b').join();
  Map<String,dynamic> item(String id,String name,int status)=>{'infohash':id,'name':name,'status':status};
  Map<String,dynamic> session({String? playback,String? command,int live=1,int encrypted=0})=>{'response':{
    'playback_url':playback??'http://127.0.0.1:6878/ace/m/$hash/session.m3u8',
    'command_url':command??'http://127.0.0.1:6878/ace/cmd/$hash/session',
    'is_live':live,'is_encrypted':encrypted,
  },'error':null};

  test('search parses grouped and flat results and deduplicates identifiers',()async{
    final client=AceLiveClient(client:MockClient((req)async{
      expect(req.url.host,'127.0.0.1');
      expect(req.url.port,6878);
      expect(req.url.path,'/search');
      expect(req.url.queryParameters['query'],'Community live');
      expect(req.followRedirects,isFalse);
      return http.Response(jsonEncode({'result':{'results':[
        {'items':[item(hash,'Community live',2),item(hash.toUpperCase(),'Duplicate',1),item('bad','Invalid',2)]},
        item(other,'Another broadcast',1),
      ]}}),200);
    }));
    addTearDown(client.close);
    final results=await client.search('Community live');
    expect(results.map((r)=>r.infohash),[hash,other]);
    expect(results.first.statusLabel,'Listed by engine · playback unverified');
  });
  test('parses documented channel identity and availability metadata safely',(){
    final result=AceLiveClient.parseSearch({'result':{'results':[
      {'items':[{
        ...item(hash,'Community TV',2),'channel_id':123,'countries':['US','us','CA'],
        'languages':['eng'],'categories':['tv'],'availability':0.75,
        'availability_updated_at':1796169600,
      }]},
      {...item(other,'Other',1),'channel_id':-1,'availability':4,'availability_updated_at':-1,'countries':'bad'},
    ]}});
    expect(result.first.channelId,123);
    expect(result.first.countries,['us','ca']);
    expect(result.first.languages,['eng']);
    expect(result.first.categories,['tv']);
    expect(result.first.availability,0.75);
    expect(result.first.availabilityUpdatedAt,isNotNull);
    expect(result.last.channelId,isNull);
    expect(result.last.availability,isNull);
    expect(result.last.availabilityUpdatedAt,isNull);
    expect(result.last.countries,isEmpty);
  });
  test('starts and explicitly stops a local live playback session',()async{
    final paths=<String>[];
    final client=AceLiveClient(client:MockClient((req)async{
      paths.add(req.url.path);
      expect(req.url.host,'127.0.0.1');
      expect(req.followRedirects,isFalse);
      if(req.url.path=='/ace/manifest.m3u8'){
        expect(req.url.queryParameters,{'format':'json','infohash':hash});
        return http.Response(jsonEncode(session()),200);
      }
      expect(req.url.queryParameters['method'],'stop');
      return http.Response('{"response":"ok","error":null}',200);
    }));
    addTearDown(client.close);
    final playback=await client.start(hash);
    expect(playback.playback.path,endsWith('.m3u8'));
    await client.stop(playback.command);
    expect(paths,['/ace/manifest.m3u8','/ace/cmd/$hash/session']);
  });
  test('rejects remote control URLs and non-live or encrypted sessions',()async{
    var stopCount=0;
    var response=session(encrypted:1);
    final client=AceLiveClient(client:MockClient((req)async{
      if(req.url.path.startsWith('/ace/cmd/')){
        stopCount++;
        return http.Response('{"response":"ok"}',200);
      }
      return http.Response(jsonEncode(response),200);
    }));
    addTearDown(client.close);
    await expectLater(client.start(hash),throwsFormatException);
    expect(stopCount,1);
    response=session(live:0);
    await expectLater(client.start(hash),throwsFormatException);
    expect(stopCount,2);
    response=session(playback:'https://remote.example/live.m3u8');
    await expectLater(client.start(hash),throwsFormatException);
    expect(stopCount,3);
    response=session(command:'http://remote.example:6878/ace/cmd/session');
    await expectLater(client.start(hash),throwsFormatException);
    expect(stopCount,3);
    await expectLater(client.start('bad'),throwsArgumentError);
  });
  test('explicit engine rejection is distinct from a malformed response',()async{
    final client=AceLiveClient(client:MockClient((_)async=>http.Response('{"response":null,"error":"session unavailable"}',200)));
    addTearDown(client.close);
    await expectLater(client.start(hash),throwsA(isA<AceEngineRejected>()));
  });
  test('unavailable engine returns an error instead of invented results',()async{
    final client=AceLiveClient(client:MockClient((_)async=>http.Response('',503)));
    addTearDown(client.close);
    await expectLater(client.search('Community live'),throwsStateError);
  });
}

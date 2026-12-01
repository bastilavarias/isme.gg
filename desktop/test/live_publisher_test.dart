import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/live_publisher.dart';

void main(){
  var now=DateTime.utc(2026,12,1,12);
  final endpoint=Uri.parse('https://publisher.example/directory.json');
  Map<String,dynamic> row({String id='broadcast-1',String event='123',bool permitted=true,String expiry='2026-12-01T13:00:00Z'})=> {
    'contentId':id,'eventId':event,'nativePlayback':permitted,'expiresAt':expiry,
    'sources':[{'label':'Primary','url':'https://publisher.example/live.m3u8','protocol':'hls'}],
  };
  setUp(()=>now=DateTime.utc(2026,12,1,12));

  test('maps publisher IDs and event IDs to the same active feed; expires locally',()async{
    final p=PublisherDirectory(clock:()=>now,client:MockClient((req)async{
      expect(req.url,endpoint);
      expect(req.followRedirects,isFalse);
      return http.Response(jsonEncode({'version':1,'broadcasts':[row()]}),200);
    }));
    addTearDown(p.close);
    await p.load(endpoint);
    expect(p.count,1);
    expect((await p.sources('123')).single.uri,(await p.content('broadcast-1')).single.uri);
    expect(await p.sources('other'),isEmpty);
    now=now.add(const Duration(hours:2));
    expect(p.count,0);
    expect(await p.content('broadcast-1'),isEmpty);
  });
  test('rejects expired, duplicate, unauthorized and invalid records',(){
    final result=PublisherDirectory.parse({'version':1,'broadcasts':[
      row(),row(),row(id:'x',permitted:false),
      row(id:'y',expiry:'2026-12-01T11:00:00Z'),row(id:'z',event:'bad'),
    ]},now);
    expect(result.length,1);
    expect(result.single.contentId,'broadcast-1');
  });
  test('invalid refresh leaves existing directory intact',()async{
    var good=true;
    final p=PublisherDirectory(clock:()=>now,client:MockClient((_)async=>
      good?http.Response(jsonEncode({'version':1,'broadcasts':[row()]}),200):
      http.Response('redirect',302)));
    addTearDown(p.close);
    await p.load(endpoint);
    good=false;
    await expectLater(p.load(endpoint),throwsStateError);
    expect(p.count,1);
    p.clear();
    expect(p.count,0);
    expect(p.endpoint,isNull);
  });
  test('invalid or unsupported endpoints rejected',(){
    expect(PublisherDirectory.parseEndpoint('http://publisher.example/feed'),isNull);
    expect(PublisherDirectory.parseEndpoint('https://user:pass@publisher.example/feed'),isNull);
    expect(PublisherDirectory.parseEndpoint('https://publisher.example/feed#x'),isNull);
    expect(PublisherDirectory.parseEndpoint(endpoint.toString()),endpoint);
  });
}

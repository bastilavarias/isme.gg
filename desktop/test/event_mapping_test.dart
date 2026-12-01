import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/live_publisher.dart';
import 'package:ismegg_desktop/live_directory_registry.dart';
import 'package:ismegg_desktop/live_sources.dart';
import 'package:ismegg_desktop/sports_catalog.dart';

void main(){
  final start=DateTime.utc(2026,12,1,11);
  var now=start.add(const Duration(hours:1));
  SportsEvent event({String id='espn-nba:456',SportLeague league=SportLeague.nba,
    String status='LIVE',DateTime? time})=>SportsEvent(id:id,title:'Community A vs B',
    league:league,start:time??start,status:status);
  Map<String,dynamic> row({List<String> keys=const ['thesportsdb:123','espn-nba:456'],
    String league='4387',bool allowed=true})=>{
    'contentId':'community-game','eventKeys':keys,'leagueId':league,
    'startsAt':'2026-12-01T11:00:00Z','endsAt':'2026-12-01T14:00:00Z',
    'expiresAt':'2026-12-01T15:00:00Z','nativePlayback':allowed,
    'sources':[{'label':'Primary','protocol':'hls','url':'https://publisher.example/live.m3u8'}],
  };
  setUp(()=>now=start.add(const Duration(hours:1)));
  test('publisher mapping requires exact provider identity and active coverage',()async{
    final directory=PublisherDirectory(clock:()=>now,client:MockClient((_)async=>
      http.Response(jsonEncode({'version':2,'broadcasts':[row()]}),200)));
    addTearDown(directory.close);
    await directory.load(Uri.parse('https://publisher.example/directory.json'));
    expect(await directory.eventSources(event()),hasLength(1));
    expect(await directory.eventSources(event(id:'123')),hasLength(1));
    expect(await directory.eventSources(event(id:'456')),isEmpty);
    expect(await directory.eventSources(event(id:'espn-nba:999')),isEmpty);
    expect(await directory.eventSources(event(league:SportLeague.football)),isEmpty);
    expect(await directory.eventSources(event(status:'FT')),isEmpty);
    expect(await directory.eventSources(event(time:start.add(const Duration(hours:2)))),isEmpty);
    expect(await directory.sources(''),isEmpty);
    now=start.subtract(const Duration(minutes:1));
    expect(await directory.eventSources(event()),isEmpty);
    now=start.add(const Duration(hours:3));
    expect(await directory.eventSources(event()),isEmpty);
  });
  test('invalid namespaces and unauthorized declarations are rejected',(){
    expect(PublisherDirectory.parse({'version':2,'broadcasts':[
      row(keys:['456']),row(keys:['espn-nba:456'],league:'4328'),row(allowed:false),
    ]},now),isEmpty);
  });
  test('Ace is accepted only for explicit v2 event mappings permitting peer redistribution',()async{
    final source={'label':'Community broadcast','protocol':'ace',
      'infohash':'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa','peerRedistribution':true};
    final mapped={...row(),'sources':[source]};
    final directory=PublisherDirectory(clock:()=>now,client:MockClient((_)async=>
      http.Response(jsonEncode({'version':2,'broadcasts':[mapped]}),200)));
    addTearDown(directory.close);
    await directory.load(Uri.parse('https://publisher.example/directory.json'));
    expect((await directory.eventSources(event())).single.aceInfohash,source['infohash']);
    expect(await directory.eventSources(event(id:'espn-nba:999')),isEmpty);
    final denied={...mapped,'sources':[{...source,'peerRedistribution':false}]};
    expect(PublisherDirectory.parse({'version':2,'broadcasts':[denied]},now),isEmpty);
    final legacy={...mapped,'eventId':'123'};
    expect(PublisherDirectory.parse({'version':1,'broadcasts':[legacy]},now),isEmpty);
    final malformed={...mapped,'sources':[{...source,'infohash':'invalid'}]};
    expect(PublisherDirectory.parse({'version':2,'broadcasts':[malformed]},now),isEmpty);
  });
  test('matching works for all configured competitions and probes direct media',()async{
    for(final league in SportLeague.values){
      final id=league.hasSportsDb?'123':league==SportLeague.pool?'wpa:${'a'*32}':'${league.espnKey}:123';
      final key=league.hasSportsDb?'thesportsdb:$id':id;
      final registry=LiveDirectoryRegistry(defaults:'https://publisher.example/directory.json',
        factory:()=>PublisherDirectory(clock:()=>now,client:MockClient((_)async=>
          http.Response(jsonEncode({'version':2,'broadcasts':[
            row(keys:[key],league:league.id)
          ]}),200))));
      final resolver=LiveSourceResolver([registry],client:MockClient((_)async=>http.Response('#EXTM3U\n#EXT-X-VERSION:3',200)));
      try{
        await registry.refresh();
        final feeds=await registry.eventSources(event(id:id,league:league));
        expect(await resolver.firstAvailable(feeds),isNotNull);
      }finally{resolver.close();registry.close();}
    }
  });
  test('merged fixture retains explicit provider identity for matching',(){
    final base=event(id:'123'),supplement=event();
    final merged=NbaScoreboard.merge([base],[supplement]).single;
    expect(merged.broadcastKeys,containsAll(['thesportsdb:123','espn-nba:456']));
  });
}

import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/sports_catalog.dart';

void main(){
  final now=DateTime.utc(2026,12,1,3,43);
  final stale={'idEvent':'123','idLeague':'4387',
    'strEvent':'Sacramento Kings vs New Orleans Pelicans',
    'strTimestamp':'2026-12-01T03:00:00','strStatus':'NS'};
  Map<String,dynamic> score(String id,String name,String state,String date)=> {
    'id':id,'name':name,'date':date,
    'status':{'type':{'state':state,'completed':state=='post'}},
  };

  test('cross-midnight live fixture is recovered and existing identity retained',()async{
    final calls=<Uri>[];
    final catalog=SportsCatalog(clock:()=>now,experimentalNbaScoreboard:true,client:MockClient((req)async{
      calls.add(req.url);
      if(req.url.host=='site.api.espn.com'){
        return http.Response(jsonEncode({'events':req.url.queryParameters['dates']=='20261130'?[
          score('401','New Orleans Pelicans at Sacramento Kings','in','2026-12-01T03:00Z'),
          score('402','Boston Celtics at Dallas Mavericks','post','2026-12-01T00:30Z'),
        ]:[]}),200);
      }
      return http.Response(jsonEncode({'events':req.url.path.endsWith('eventspastleague.php')?[stale]:[]}),200);
    }));
    addTearDown(catalog.close);
    final events=await catalog.load(SportLeague.nba);
    expect(events.length,2);
    final live=events.singleWhere((event)=>event.statusLabel=='Live (reported)');
    expect(live.id,'123');
    expect(live.statusSource,'ESPN');
    expect(events.singleWhere((e)=>e.id=='espn-nba:402').statusLabel,'Finished');
    expect(calls.where((u)=>u.host=='site.api.espn.com').map((u)=>u.queryParameters['dates']),containsAll(['20261130','20261201']));
  });

  test('partial provider failure does not hide recovered games',()async{
    final catalog=SportsCatalog(clock:()=>now,experimentalNbaScoreboard:true,client:MockClient((req)async{
      if(req.url.host=='site.api.espn.com'||req.url.path.endsWith('eventsday.php'))return http.Response('',503);
      return http.Response(jsonEncode({'events':req.url.path.endsWith('eventspastleague.php')?[stale]:[]}),200);
    }));
    addTearDown(catalog.close);
    final events=await catalog.load(SportLeague.nba);
    expect(events.single.id,'123');
    expect(events.single.status,'NS');
    expect(events.single.statusLabel,isNot('Live (reported)'));
  });

  test('disabled experimental provider never makes ESPN requests',()async{
    final catalog=SportsCatalog(clock:()=>now,experimentalNbaScoreboard:false,client:MockClient((req)async{
      expect(req.url.host,'www.thesportsdb.com');
      return http.Response('{"events":[]}',200);
    }));
    addTearDown(catalog.close);
    expect(await catalog.load(SportLeague.nba),isEmpty);
  });
}

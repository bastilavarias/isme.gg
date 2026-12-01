import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/sports_catalog.dart';

void main(){
  test('TV lookup uses only exact event rows and preserves territory',(){
    expect(SportsCatalog.parseBroadcasters({'tvevent':[
      {'idEvent':'123','strChannel':'Community TV','strCountry':'Philippines'},
      {'idEvent':'123','strChannel':'Community TV','strCountry':'Philippines'},
      {'idEvent':'999','strChannel':'Other TV'},
    ]},'123'),['Community TV (Philippines)']);
    expect(SportsCatalog.parseBroadcasters({'tvevent':null},'123'),isEmpty);
  });
  test('optional broadcaster metadata preserves scoreboard labels on lookup failure',()async{
    const event=SportsEvent(id:'123',title:'Community event',league:SportLeague.nba,start:null,
      status:'LIVE',broadcasterLabels:['Community TV']);
    final catalog=SportsCatalog(client:MockClient((request)async{
      expect(request.url.path,endsWith('/lookuptv.php'));
      expect(request.url.queryParameters['id'],'123');
      return http.Response('',503);
    }));
    addTearDown(catalog.close);
    expect(await catalog.broadcasterLabels(event),['Community TV']);
  });
  test('ESPN broadcast names are parsed as labels, never streams',(){
    final events=NbaScoreboard.parse({'events':[{
      'id':'456','date':'2026-12-01T11:00:00Z','name':'Community Blue at Community Gold',
      'status':{'type':{'state':'in'}},
      'competitions':[{'broadcasts':[{'market':'national','names':['Community TV']}]}],
    }]});
    expect(events.single.broadcasterLabels,['Community TV (national)']);
  });
}

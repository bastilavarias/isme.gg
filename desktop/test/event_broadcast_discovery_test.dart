import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/ace_live.dart';
import 'package:ismegg_desktop/event_broadcast_discovery.dart';
import 'package:ismegg_desktop/sports_catalog.dart';

void main(){
  const game=SportsEvent(id:'123',title:'Community Blue vs Community Gold',
    league:SportLeague.nba,start:null,status:'LIVE');
  const channel=AceLiveResult(name:'Community Basketball TV',
    infohash:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',status:2);
  const fixture=AceLiveResult(name:'Community Blue vs Community Gold',
    infohash:'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',status:2);

  test('generic league channel is not a fixture and cannot end discovery early',()async{
    final queries=<String>[];
    final discovery=EventBroadcastDiscovery((term)async{
      queries.add(term);
      if(term==game.league.label)return [channel];
      if(term==game.league.sport)return [fixture];
      return [];
    });
    final result=await discovery.discover(game);
    expect(queries,[game.title,game.league.label,game.league.sport]);
    expect(result.matches,[fixture]);
    expect(result.channels,[channel]);
  });

  test('generic-only results are never promoted to event matches',()async{
    final result=await EventBroadcastDiscovery((_)async=>[channel]).discover(game);
    expect(result.matches,isEmpty);
    expect(result.channels,[channel]);
  });

  test('exact name search remains available independently of widgets',()async{
    final result=await EventBroadcastDiscovery((_)async=>[fixture,channel]).discover(game);
    expect(result.matches,[fixture]);
    expect(result.channels,[channel]);
  });
}

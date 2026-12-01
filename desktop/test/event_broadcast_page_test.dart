import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg_desktop/live_p2p_notice.dart';
import 'package:ismegg_desktop/ace_live.dart';
import 'package:ismegg_desktop/ace_runtime.dart';
import 'package:ismegg_desktop/event_broadcast_page.dart';
import 'package:ismegg_desktop/sports_catalog.dart';

void main(){
  const event=SportsEvent(id:'123',title:'Community Blue vs Community Gold',
    league:SportLeague.nba,start:null,status:'LIVE',homeTeam:'Community Blue',awayTeam:'Community Gold');
  const match=AceLiveResult(name:'Community Gold vs Community Blue',infohash:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',status:2);
  const other=AceLiveResult(name:'Community Blue vs Community Red',infohash:'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',status:2);
  const replay=AceLiveResult(name:'Community Blue vs Community Gold highlights',infohash:'cccccccccccccccccccccccccccccccccccccccc',status:2);

  test('conservative matching requires both names and rejects highlights',(){
    expect(EventBroadcastMatcher.query(event),event.title);
    expect(EventBroadcastMatcher.matches(event,match),isTrue);
    expect(EventBroadcastMatcher.matches(event,other),isFalse);
    expect(EventBroadcastMatcher.matches(event,replay),isFalse);
    const short=AceLiveResult(name:'Blue vs Gold',infohash:'dddddddddddddddddddddddddddddddddddddddd',status:2);
    expect(EventBroadcastMatcher.matches(event,short),isTrue);
  });
  test('fixture formats across all supported sports',(){
    AceLiveResult result(String name)=>AceLiveResult(name:name,infohash:match.infohash,status:2);
    const football=SportsEvent(id:'2',title:'Community City FC vs Riverside AFC',
      league:SportLeague.football,start:null,status:'LIVE');
    const fight=SportsEvent(id:'3',title:'Alex Morgan vs Taylor Rivera',
      league:SportLeague.ufc,start:null,status:'LIVE');
    const race=SportsEvent(id:'4',title:'Community Grand Prix',
      league:SportLeague.f1,start:null,status:'LIVE');
    expect(EventBroadcastMatcher.matches(football,result('Community City vs Riverside')),isTrue);
    expect(EventBroadcastMatcher.matches(football,result('Community City vs Other')),isFalse);
    expect(EventBroadcastMatcher.matches(fight,result('Morgan vs Rivera')),isTrue);
    expect(EventBroadcastMatcher.matches(fight,result('Morgan vs Other')),isFalse);
    expect(EventBroadcastMatcher.matches(race,result('Community Grand Prix live')),isTrue);
    expect(EventBroadcastMatcher.matches(race,result('Community Grand Prix replay')),isFalse);
    expect(EventBroadcastMatcher.matches(race,result('Formula 1 channel')),isFalse);
    expect(EventBroadcastMatcher.fallbackQueries(football),['Premier League','Football']);
    expect(EventBroadcastMatcher.fallbackQueries(fight),['UFC','MMA']);
    expect(EventBroadcastMatcher.fallbackQueries(race),['Formula 1','Motorsport']);
  });
  for(final league in SportLeague.values){
    testWidgets('${league.label} falls back to sport discovery',(tester)async{
      final fixture=SportsEvent(id:'8',title:'Community event',league:league,start:null,status:'LIVE');
      final channel=AceLiveResult(name:'${league.sport} community channel',infohash:match.infohash,status:2);
      final queries=<String>[];
      await tester.pumpWidget(MaterialApp(home:EventBroadcastPanel(event:fixture,onSelected:(_){},
        ready:()async=>AceRuntimeStatus.ready,search:(term)async{
          queries.add(term);return term==league.sport?[channel]:[];
        })));
      await tester.pumpAndSettle();
      expect(queries,[fixture.title,...EventBroadcastMatcher.fallbackQueries(fixture)]);
      expect(find.text(channel.name),findsNothing);
      await tester.ensureVisible(find.text('Browse other channels'));
    await tester.tap(find.text('Browse other channels'));
      await tester.pumpAndSettle();
      expect(find.text(channel.name),findsOneWidget);
      expect(find.textContaining('Coverage unconfirmed'),findsOneWidget);
      expect(find.byType(TextField),findsOneWidget);
    });
  }
  testWidgets('Watch discovers automatically with no input and returns selected broadcast after consent',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    AceLiveResult? selected;
    var calls=0;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(
      onPressed:()async{
        selected=await Navigator.of(context).push<AceLiveResult>(MaterialPageRoute(
          builder:(_)=>EventBroadcastPanel(event:event,prefs:prefs,onSelected:(result)=>Navigator.of(context).pop(result),ready:()async=>AceRuntimeStatus.ready,
            search:(query)async{calls++;expect(query,event.title);return [other,match,replay];})));
      },child:const Text('Watch'),
    )))));
    await tester.tap(find.text('Watch'));
    await tester.pumpAndSettle();
    expect(calls,1);
    expect(find.byType(TextField),findsOneWidget);
    expect(find.text(match.name),findsOneWidget);
    expect(find.text(other.name),findsNothing);
    expect(find.text(replay.name),findsNothing);
    expect(selected,isNull);
    await tester.tap(find.text('Play & enable P2P'));
    await tester.pumpAndSettle();
    expect(selected,same(match));
    expect(liveP2pAcknowledged(prefs),isTrue);
    expect(find.byType(AlertDialog),findsNothing);
    selected=null;
    await tester.tap(find.text('Watch'));
    await tester.pumpAndSettle();
    expect(find.text('Play & enable P2P'),findsNothing);
    await tester.tap(find.text(match.name));
    await tester.pumpAndSettle();
    expect(selected,same(match));
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('league fallback preserves general channel results without claiming coverage',(tester)async{
    const channel=AceLiveResult(name:'NBA community channel',infohash:'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',status:2);
    final queries=<String>[];
    await tester.pumpWidget(MaterialApp(home:EventBroadcastPanel(event:event,onSelected:(_){},
      ready:()async=>AceRuntimeStatus.ready,search:(query)async{
        queries.add(query);
        return query==event.title?[]:[channel];
      })));
    await tester.pumpAndSettle();
    expect(queries,[event.title,'NBA','Basketball']);
    expect(find.text('Choose a channel'),findsNothing);
    expect(find.text('No matching broadcast available right now.'),findsOneWidget);
    expect(find.text(channel.name),findsNothing);
    await tester.ensureVisible(find.text('Browse other channels'));
    await tester.tap(find.text('Browse other channels'));
    await tester.pumpAndSettle();
    expect(find.text(channel.name),findsOneWidget);
    expect(find.textContaining('Coverage unconfirmed'),findsOneWidget);
    expect(find.byType(TextField),findsOneWidget);
  });
  testWidgets('manual query is sent unchanged and results are displayed without a fixture match',(tester)async{
    const channel=AceLiveResult(name:'Community Arts Channel',infohash:'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',status:2);
    final queries=<String>[];
    await tester.pumpWidget(MaterialApp(home:EventBroadcastPanel(event:event,onSelected:(_){},
      ready:()async=>AceRuntimeStatus.ready,search:(query)async{
        queries.add(query);
        return query=='Community Arts'?[channel,channel]:[];
      })));
    await tester.pumpAndSettle();
    final field=find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text,event.title);
    queries.clear();
    await tester.enterText(field,'Community Arts');
    await tester.tap(find.widgetWithText(FilledButton,'Search'));
    await tester.pumpAndSettle();
    expect(queries,['Community Arts']);
    expect(find.text('Search results'),findsOneWidget);
    expect(find.text(channel.name),findsOneWidget);
    expect(find.textContaining('Coverage unconfirmed'),findsOneWidget);
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('empty search gives unavailable state with optional keyword search',(tester)async{
    await tester.pumpWidget(MaterialApp(home:EventBroadcastPanel(event:event,onSelected:(_){},
      ready:()async=>AceRuntimeStatus.ready,search:(_)async=>[])));
    await tester.pumpAndSettle();
    expect(find.text('No matching broadcast available right now.'),findsOneWidget);
    expect(find.text('Retry'),findsOneWidget);
    expect(find.byType(TextField),findsOneWidget);
  });
}

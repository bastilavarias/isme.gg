import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
  });
  testWidgets('Watch discovers automatically with no input and returns selected broadcast after consent',(tester)async{
    AceLiveResult? selected;
    var calls=0;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(
      onPressed:()async{
        selected=await Navigator.of(context).push<AceLiveResult>(MaterialPageRoute(
          builder:(_)=>EventBroadcastPage(event:event,ready:()async=>AceRuntimeStatus.ready,
            search:(query)async{calls++;expect(query,event.title);return [other,match,replay];})));
      },child:const Text('Watch'),
    )))));
    await tester.tap(find.text('Watch'));
    await tester.pumpAndSettle();
    expect(calls,1);
    expect(find.byType(TextField),findsNothing);
    expect(find.text(match.name),findsOneWidget);
    expect(find.text(other.name),findsNothing);
    expect(find.text(replay.name),findsNothing);
    expect(selected,isNull);
    await tester.tap(find.text(match.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(selected,same(match));
  });
  testWidgets('empty search gives unavailable state without manual configuration',(tester)async{
    await tester.pumpWidget(MaterialApp(home:EventBroadcastPage(event:event,
      ready:()async=>AceRuntimeStatus.ready,search:(_)async=>[other])));
    await tester.pumpAndSettle();
    expect(find.text('No matching broadcast available right now.'),findsOneWidget);
    expect(find.text('Retry'),findsOneWidget);
    expect(find.byType(TextField),findsNothing);
  });
}

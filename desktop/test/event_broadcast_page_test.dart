import 'dart:async';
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
    league:SportLeague.nba,start:null,status:'LIVE');
  const listings=[
    BroadcasterListing(name:'Community Sports',provider:'Example',country:'US'),
    BroadcasterListing(name:'Community Regional',provider:'Example',market:'away'),
  ];
  const channel=AceLiveResult(name:'Community Sports',infohash:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',status:2);

  testWidgets('waits for broadcaster metadata before issuing channel queries',(tester)async{
    final pending=Completer<List<BroadcasterListing>>();
    final queries=<String>[];
    await tester.pumpWidget(MaterialApp(home:EventBroadcastPanel(event:event,onSelected:(_){},
      loadBroadcasters:()=>pending.future,ready:()async=>AceRuntimeStatus.ready,
      search:(term)async{queries.add(term);return [channel];})));
    expect(queries,isEmpty);
    expect(find.text('Checking broadcaster schedule…'),findsOneWidget);
    pending.complete(listings);
    await tester.pumpAndSettle();
    expect(queries,['Community Sports','Community Regional']);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,'Community Sports');
    expect(find.textContaining('Community Sports (US)'),findsOneWidget);
    expect(find.text('Scheduled channel search results'),findsOneWidget);
    expect(find.textContaining('Coverage unconfirmed'),findsOneWidget);
  });

  testWidgets('streaming-only schedule prefills metadata without inventing a TV channel',(tester)async{
    final queries=<String>[];
    await tester.pumpWidget(MaterialApp(home:EventBroadcastPanel(event:event,onSelected:(_){},
      loadBroadcasters:()async=>const [
        BroadcasterListing(name:'Community Streaming CLE',provider:'Example',medium:'Streaming'),
      ],
      ready:()async=>AceRuntimeStatus.ready,search:(term)async{queries.add(term);return [];})));
    await tester.pumpAndSettle();
    expect(queries,isEmpty);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,'Community Streaming CLE');
    expect(find.text('No scheduled TV channels listed.'),findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton,'Search'));
    await tester.pumpAndSettle();
    expect(queries,['Community Streaming CLE']);
    expect(find.text('No broadcasts returned for this search.'),findsOneWidget);
  });
  testWidgets('missing broadcaster metadata leaves manual input blank',(tester)async{
    var calls=0;
    await tester.pumpWidget(MaterialApp(home:EventBroadcastPanel(event:event,onSelected:(_){},
      ready:()async=>AceRuntimeStatus.ready,search:(_)async{calls++;return [];})));
    await tester.pumpAndSettle();
    expect(calls,0);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,isEmpty);
    expect(find.text('No scheduled broadcasters available.'),findsOneWidget);
    await tester.enterText(find.byType(TextField),'Community Sports');
    await tester.tap(find.widgetWithText(FilledButton,'Search'));
    await tester.pumpAndSettle();
    expect(calls,1);
    expect(find.text('No broadcasts returned for this search.'),findsOneWidget);
  });

  testWidgets('manual search preserves explicit query and selection requires consent',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    final queries=<String>[];
    AceLiveResult? selected;
    await tester.pumpWidget(MaterialApp(home:EventBroadcastPanel(event:event,prefs:prefs,
      onSelected:(result)=>selected=result,loadBroadcasters:()async=>listings,
      ready:()async=>AceRuntimeStatus.ready,search:(term)async{queries.add(term);return [channel,channel];})));
    await tester.pumpAndSettle();
    queries.clear();
    await tester.enterText(find.byType(TextField),'Community Arts');
    await tester.tap(find.widgetWithText(FilledButton,'Search'));
    await tester.pumpAndSettle();
    expect(queries,['Community Arts']);
    expect(find.text('Search results'),findsOneWidget);
    expect(selected,isNull);
    final play=find.text('Play & enable P2P');
    await tester.ensureVisible(play);
    await tester.tap(play);
    await tester.pumpAndSettle();
    expect(selected,same(channel));
    expect(liveP2pAcknowledged(prefs),isTrue);
  });
}

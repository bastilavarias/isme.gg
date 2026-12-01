import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg_desktop/sports_browse.dart';
import 'package:ismegg_desktop/sports_catalog.dart';
import 'package:ismegg_desktop/sports_hub_widgets.dart';

void main(){
  SportsEvent event(String id,String title,String status,{DateTime? start})=>SportsEvent(
    id:id,title:title,league:SportLeague.nba,start:start,status:status);
  test('hero prefers reported live events, then future events, never completed games',(){
    final finished=event('1','Finished game','FT');
    final upcoming=event('2','Next game','',start:DateTime.now().add(const Duration(days:1)));
    final live=event('3','Live game','LIVE');
    expect(featuredSportsEvent([finished,upcoming,live]),same(live));
    expect(featuredSportsEvent([finished,upcoming]),same(upcoming));
    expect(featuredSportsEvent([finished]),isNull);
    expect(filterSportsEvents([finished,upcoming,live],SportsHubFilter.live,{}),[live]);
    expect(filterSportsEvents([finished,upcoming,live],SportsHubFilter.upcoming,{}),[upcoming]);
    expect(filterSportsEvents([finished,upcoming,live],SportsHubFilter.favorites,{'1'}),[finished]);
  });

  test('overview preview is bounded and includes different sports',(){
    final start=DateTime.now().add(const Duration(days:1));
    final rows=[
      for(var i=0;i<20;i++)event('$i','Basketball $i','NS',start:start.add(Duration(minutes:i))),
      SportsEvent(id:'f',title:'Football fixture',league:SportLeague.football,start:start.add(const Duration(hours:1)),status:'NS'),
      SportsEvent(id:'m',title:'MMA fixture',league:SportLeague.ufc,start:start.add(const Duration(hours:2)),status:'NS'),
    ];
    final preview=featuredUpcoming(rows,limit:4);
    expect(preview,hasLength(4));
    expect(preview.map((e)=>e.league),containsAll([SportLeague.nba,SportLeague.football,SportLeague.ufc]));
  });

  test('artwork is optional and restricted to provider HTTPS hosts',(){
    final row={'idEvent':'123','idLeague':'4387','strEvent':'A vs B',
      'strHomeTeam':'A','strAwayTeam':'B','strThumb':'https://www.thesportsdb.com/images/media/event/thumb/example.jpg'};
    final parsed=SportsEvent.fromJson(row,SportLeague.nba)!;
    expect(parsed.artwork,row['strThumb']);
    expect(parsed.homeTeam,'A');
    expect(parsed.awayTeam,'B');
    expect(SportsEvent.imageUrl('http://www.thesportsdb.com/image.jpg'),isNull);
    expect(SportsEvent.imageUrl('https://other.example/image.jpg'),isNull);
    expect(SportsEvent.imageUrl('https://www.thesportsdb.com@other.example/image.jpg'),isNull);
    expect(SportsEvent.fromJson({...row,'strThumb':null},SportLeague.nba)!.artwork,isNull);
  });

  testWidgets('no live fixtures gives a compact honest state and bounded schedule preview',(tester)async{
    final start=DateTime.now().toUtc().add(const Duration(days:1));
    final catalog=SportsCatalog(experimentalNbaScoreboard:false,client:MockClient((req)async{
      if(req.url.host=='wpapool.com')return http.Response('BEGIN:VCALENDAR\nEND:VCALENDAR',200);
      final league=req.url.queryParameters['l']??req.url.queryParameters['id'];
      return http.Response(jsonEncode({'events':league=='4387'?[
        for(var i=0;i<20;i++){'idEvent':'${100+i}','idLeague':'4387','strEvent':'Future fixture $i',
          'strTimestamp':start.add(Duration(minutes:i)).toIso8601String(),'strStatus':'NS'},
      ]:[]}),200);
    }));
    addTearDown(catalog.close);
    await tester.binding.setSurfaceSize(const Size(1200,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    var searches=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:SportsBrowse(catalog:catalog,onSearch:()=>searches++)))));
    await tester.pumpAndSettle();
    expect(find.text('No live events reported'),findsOneWidget);
    expect(find.byType(SportsHero),findsNothing);
    expect(find.byType(SportsEventCard),findsNWidgets(8));
    expect(find.byType(ChoiceChip),findsNothing);
    await tester.tap(find.text('Browse live channels'));
    expect(searches,1);
    await tester.ensureVisible(find.text('View upcoming schedule'));
    await tester.tap(find.text('View upcoming schedule'));
    await tester.pumpAndSettle();
    expect(find.byType(SportsEventCard),findsNWidgets(12));
    expect(tester.takeException(),isNull);
  });

  testWidgets('hub presents live and upcoming sections, filtering and persisted favorites',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    final catalog=SportsCatalog(client:MockClient((req)async{
      final league=req.url.queryParameters['l']??req.url.queryParameters['id'];
      if(league!='4387')return http.Response('{"events":null}',200);
      return http.Response(jsonEncode({'events':[
        {'idEvent':'10','idLeague':'4387','strEvent':'Live fixture','strStatus':'LIVE'},
        {'idEvent':'11','idLeague':'4387','strEvent':'Future fixture','strTimestamp':DateTime.now().toUtc().add(const Duration(days:1)).toIso8601String()},
        {'idEvent':'12','idLeague':'4387','strEvent':'Completed fixture','strStatus':'FT'},
      ]}),200);
    }));
    addTearDown(catalog.close);
    await tester.binding.setSurfaceSize(const Size(1200,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    SportsEvent? watchedEvent;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:SportsBrowse(catalog:catalog,prefs:prefs,onPlaySource:(_)=>fail('No source configured'),onWatchEvent:(event,resolve)async{watchedEvent=event;expect(await resolve(),isNull);})))));
    await tester.pumpAndSettle();
    expect(find.text('FEATURED LIVE EVENT'),findsOneWidget);
    expect(find.text('Featured sports'),findsOneWidget);
    expect(find.byType(ChoiceChip),findsNothing);
    expect(find.text('Basketball · NBA'),findsNothing);
    expect(find.text('NBA League Pass'),findsNothing);
    expect(find.text('Official provider'),findsNothing);
    expect(find.byTooltip('Official viewing options'),findsNothing);
    expect(find.byKey(const ValueKey('sports-event-10')),findsOneWidget);
    expect(find.byKey(const ValueKey('sports-event-11')),findsOneWidget);
    expect(find.byKey(const ValueKey('sports-event-12')),findsOneWidget);
    final completed=find.byKey(const ValueKey('sports-event-12'));
    final details=find.descendant(of:completed,matching:find.text('Details'));
    await tester.ensureVisible(details);
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(find.textContaining('This event has ended.'),findsOneWidget);
    expect(find.text('Add source'),findsNothing);
    expect(find.text('Browse live network'),findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    final liveCard=find.byKey(const ValueKey('sports-event-10'));
    final watch=find.descendant(of:liveCard,matching:find.text('Watch'));
    await tester.ensureVisible(watch);
    await tester.tap(watch);
    await tester.pumpAndSettle();
    expect(watchedEvent?.id,'10');
    expect(find.byType(AlertDialog),findsNothing);
    expect(find.text('Add source'),findsNothing);
    final liveFilter=find.text('Live now · 1');
    await tester.ensureVisible(liveFilter);
    await tester.tap(liveFilter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sports-event-11')),findsNothing);
    final card=find.byKey(const ValueKey('sports-event-10'));
    final bookmark=find.descendant(of:card,matching:find.byTooltip('Add favorite'));
    await tester.ensureVisible(bookmark);
    await tester.tap(bookmark);
    await tester.pumpAndSettle();
    expect(prefs.getStringList('desktop.live.eventFavorites.v1'),['10']);
    final favorites=find.text('Favorites');
    await tester.ensureVisible(favorites);
    await tester.tap(favorites);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sports-event-10')),findsOneWidget);
    expect(find.byKey(const ValueKey('sports-event-12')),findsNothing);
    expect(tester.takeException(),isNull);
  });
}

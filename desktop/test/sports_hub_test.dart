import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg_desktop/sports_browse.dart';
import 'package:ismegg_desktop/sports_catalog.dart';
import 'package:ismegg_desktop/sports_hub_widgets.dart';
import 'package:ismegg_desktop/sports_artwork.dart';
import 'package:ismegg_desktop/ace_search_dialog.dart';

void main(){
  SportsEvent event(String id,String title,String status,{DateTime? start})=>SportsEvent(
    id:id,title:title,league:SportLeague.nba,start:start,status:status);
  test('live events and schedule filtering retain actual reported status',(){
    final finished=event('1','Finished game','FT');
    final upcoming=event('2','Next game','',start:DateTime.now().add(const Duration(days:1)));
    final live=event('3','Live game','LIVE');
    expect(featuredSportsEvent([finished,upcoming,live]),same(live));
    expect(filterSportsEvents([finished,upcoming,live],SportsHubFilter.live),[live]);
    expect(filterSportsEvents([finished,upcoming,live],SportsHubFilter.upcoming),[upcoming]);
    expect(SportsHubFilter.values,hasLength(3));
  });
  test('upcoming preview is bounded and includes different sports',(){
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
  test('provider artwork is restricted to provider HTTPS hosts and featured photos are credited',(){
    expect(SportsEvent.imageUrl('http://www.thesportsdb.com/image.jpg'),isNull);
    expect(SportsEvent.imageUrl('https://other.example/image.jpg'),isNull);
    expect(SportsEvent.imageUrl('https://www.thesportsdb.com@other.example/image.jpg'),isNull);
    expect(sportPhotos.keys,containsAll(['Basketball','MMA','Football','Billiards','Motorsport']));
    for(final photo in sportPhotos.values){
      expect(Uri.parse(photo.url).host,'upload.wikimedia.org');
      expect(photo.author,isNotEmpty);
      expect(photo.licenseUrl.host,'creativecommons.org');
    }
  });
  SportsCatalog catalog({bool live=false,int count=20}){
    final start=DateTime.now().toUtc().add(const Duration(days:1));
    return SportsCatalog(experimentalNbaScoreboard:false,client:MockClient((req)async{
      if(req.url.host=='wpapool.com')return http.Response('BEGIN:VCALENDAR\nEND:VCALENDAR',200);
      final league=req.url.queryParameters['l']??req.url.queryParameters['id'];
      return http.Response(jsonEncode({'events':league=='4387'?[
        if(live){'idEvent':'10','idLeague':'4387','strEvent':'Live fixture','strStatus':'LIVE'},
        for(var i=0;i<count;i++){'idEvent':'${100+i}','idLeague':'4387','strEvent':'Future fixture $i',
          'strTimestamp':start.add(Duration(minutes:i)).toIso8601String(),'strStatus':'NS'},
      ]:[]}),200);
    }));
  }
  testWidgets('hero grows with wrapped titles and keeps Watch visible',(tester)async{
    final fixture=event('10','Philadelphia 76ers vs Memphis Grizzlies','LIVE');
    var opened=0;
    await tester.binding.setSurfaceSize(const Size(1280,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    for(final width in [1200.0,550.0,360.0]){
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:
        Align(alignment:Alignment.topLeft,child:SizedBox(width:width,child:SportsHero(
          event:fixture,onOpen:()=>opened++,onSearch:null)))))));
      await tester.pumpAndSettle();
      expect(tester.takeException(),isNull);
      expect(find.text('Live'),findsOneWidget);
      expect(find.textContaining('REPORTED'),findsNothing);
      final hero=tester.getRect(find.byType(SportsHero));
      final button=find.text('Watch');
      expect(tester.getRect(button).bottom,lessThanOrEqualTo(hero.bottom));
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(opened,3);
  });

  testWidgets('home uses exactly five featured posters and bounded preview, discover opens event filters',(tester)async{
    final data=catalog();
    addTearDown(data.close);
    await tester.binding.setSurfaceSize(const Size(1200,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:SportsBrowse(catalog:data,onAcePlay:(_){})))));
    await tester.pumpAndSettle();
    final posters=tester.widgetList<SportPoster>(find.byType(SportPoster));
    expect(posters.map((p)=>p.title),['NBA','UFC','Football','Billiards','Formula 1']);
    expect(find.text('No live events reported'),findsOneWidget);
    expect(find.byType(SportsHero),findsNothing);
    expect(tester.getTopLeft(find.byKey(const ValueKey('sports-no-live'))).dy,
      lessThan(tester.getTopLeft(find.text('Featured sports')).dy));
    expect(find.byType(SportsEventCard),findsNWidgets(8));
    expect(find.descendant(of:find.byType(SportsEventCard),matching:find.byType(SportsArtwork)),findsNothing);
    expect(find.text('Photo credits'),findsNothing);
    expect(find.byType(ChoiceChip),findsNothing);
    expect(find.byTooltip('Add favorite'),findsNothing);
    expect(find.text('Favorites'),findsNothing);
    final nba=find.byWidgetPredicate((w)=>w is SportPoster&&w.title=='NBA');
    await tester.ensureVisible(nba);
    await tester.tap(nba);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sports-event-search')),findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>),findsNWidgets(4));
    expect(find.byType(SportsEventCard),findsNWidgets(12));
    final search=find.byKey(const ValueKey('sports-event-search'));
    await tester.ensureVisible(search);
    await tester.enterText(search,'Future fixture 19');
    await tester.pumpAndSettle();
    expect(find.byType(SportsEventCard),findsOneWidget);
    expect(find.text('Future fixture 19'),findsOneWidget);
    await tester.ensureVisible(find.text('Live channels'));
    await tester.tap(find.text('Live channels'));
    await tester.pumpAndSettle();
    expect(find.byType(AceSearchPanel),findsOneWidget);
    expect(find.byType(SportsEventCard),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('reported live event retains Watch action and no favorites UI',(tester)async{
    SharedPreferences.setMockInitialValues({'desktop.live.eventFavorites.v1':['10']});
    final prefs=await SharedPreferences.getInstance();
    final data=catalog(live:true,count:1);
    addTearDown(data.close);
    await tester.binding.setSurfaceSize(const Size(1200,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    SportsEvent? watched;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:SportsBrowse(catalog:data,prefs:prefs,onWatchEvent:(event,resolve)async{
        watched=event;expect(await resolve(),isNull);
      })))));
    await tester.pumpAndSettle();
    expect(find.text('FEATURED LIVE EVENT'),findsOneWidget);
    expect(find.byKey(const ValueKey('sports-no-live')),findsNothing);
    expect(tester.getTopLeft(find.text('Live now')).dy,
      lessThan(tester.getTopLeft(find.text('Featured sports')).dy));
    expect(tester.getTopLeft(find.byKey(const ValueKey('sports-event-10'))).dy,
      lessThan(tester.getTopLeft(find.text('Featured sports')).dy));
    final watch=find.descendant(of:find.byKey(const ValueKey('sports-event-10')),matching:find.text('Watch'));
    await tester.ensureVisible(watch);
    await tester.tap(watch);
    await tester.pumpAndSettle();
    expect(watched?.id,'10');
    expect(find.byTooltip('Add favorite'),findsNothing);
    expect(find.byTooltip('Remove favorite'),findsNothing);
    expect(prefs.getStringList('desktop.live.eventFavorites.v1'),['10']);
    expect(tester.takeException(),isNull);
  });
}

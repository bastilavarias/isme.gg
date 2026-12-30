import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/main.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/source_availability.dart';
import 'package:ismegg/mobile/mobile_home.dart';
import 'package:ismegg/mobile/mobile_library.dart';
import 'package:ismegg/mobile/mobile_details.dart';
import 'package:ismegg/mobile/mobile_discovery.dart';

class MobileTestEngine extends NativeEngine{
  static const film=Movie(id:'imdb:tt1234567',title:'Example film');
  static const show=Movie(id:'imdb:tt1234568',title:'Example series',type:'Series');
  @override Future<CatalogSnapshot> catalogSnapshot(String collection,{String mode='normal',String query=''}) async=>
    CatalogSnapshot(['trending','weekly_movies'].contains(collection)?[film]:['series','weekly_tv'].contains(collection)?[show]:[],cacheHit:true,stale:false);
  @override Future<List<WatchProvider>> watchPlatforms({String mode='normal',bool artworkOnly=false})async=>[];
  @override Future<String?> providerFor(Movie movie) async=>null;
  final availabilityIds=<String>[];
  @override Future<String> checkSourceAvailability(Movie item) async {
    availabilityIds.add(item.id);
    return item.id.endsWith(':s2:e1')?'limited':'found';
  }
  @override Future<List<Season>> seasons(Movie show) async=>const [Season(1,'Season 1'),Season(2,'Season 2')];
  @override Future<List<Episode>> episodes(Movie show,int season)async=>[Episode(number:1,title:'Pilot $season'),const Episode(number:2,title:'Episode 2')];
}
void main(){
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // Restore the process-wide cache outside the per-test fake clock.
    await SourceAvailabilityService.shared.check(
      '', () async => throw StateError('Unexpected lookup'), isCurrent: () => false);
  });
  test('TV always keeps its existing shell; phone uses a separate shell',()async{
    SharedPreferences.setMockInitialValues({});
    final history=History.inMemory(await SharedPreferences.getInstance());
    final engine=MobileTestEngine();addTearDown(engine.dispose);
    expect(deviceHome(engine,history),isA<MobileHome>());
    engine.tv=true;
    expect(deviceHome(engine,history),isA<CinemaHome>());
  });
  test('watch progress remains backward compatible',()async{
    SharedPreferences.setMockInitialValues({});
    final history=History.inMemory(await SharedPreferences.getInstance());
    final library=MobileLibrary(history);
    const film=MobileTestEngine.film;
    await history.save(film,const Duration(seconds:30),const Duration(seconds:100));
    expect(library.fraction(film),.3);
    expect(history.position(film),const Duration(seconds:30));
  });
  testWidgets('mobile shell switches navigation without TV expansion',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final engine=MobileTestEngine();addTearDown(engine.dispose);
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final history=History.inMemory(await SharedPreferences.getInstance());
    await tester.pumpWidget(MaterialApp(theme:cinemaTheme(),home:deviceHome(engine,history)));
    await tester.pumpAndSettle();
    for(final label in ['Home','Search','My List']){
      expect(find.byKey(ValueKey('mobile-nav-$label')),findsOneWidget);
    }
    for(final label in ['Movies','TV Series','Anime','Pinoy']){
      expect(find.byKey(ValueKey('mobile-nav-$label')),findsNothing);
    }
    expect(find.text('Browse'),findsNothing);
    expect(find.text('My List'),findsOneWidget);
    expect(find.byKey(const ValueKey('mobile-bottom-nav')),findsOneWidget);
    expect(find.byKey(const ValueKey('mobile-side-nav')),findsNothing);
    await tester.scrollUntilVisible(find.text('Explore platforms'),240,
      scrollable:find.descendant(of:find.byKey(const PageStorageKey('mobile-home')),matching:find.byType(Scrollable)).first);
    expect(find.text('Explore platforms'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mobile-nav-Search')));await tester.pumpAndSettle();
    final field=find.byKey(const ValueKey('mobile-search-field'));
    expect(field,findsOneWidget);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus,isFalse);
    expect(find.text('Browse categories'),findsOneWidget);
    expect(find.text('Recent searches'),findsNothing);
    final movies=find.byKey(const ValueKey('mobile-discover-Movies'));
    final series=find.byKey(const ValueKey('mobile-discover-TV Series'));
    expect(tester.getSize(movies).width,closeTo(358,1));
    expect(tester.getSize(movies).height,116);
    expect(tester.getTopLeft(movies).dx,tester.getTopLeft(series).dx);
    expect(tester.getTopLeft(series).dy,greaterThan(tester.getBottomLeft(movies).dy));
    await tester.enterText(field,'Example');await tester.pumpAndSettle();
    expect(find.text('Browse categories'),findsNothing);
    expect(find.byTooltip('Clear search'),findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));await tester.pumpAndSettle();
    expect(find.text('Browse categories'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mobile-discover-Movies')));await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar,'Movies'),findsOneWidget);
    await tester.tap(find.byType(BackButton));await tester.pumpAndSettle();
    expect(find.text('Browse categories'),findsOneWidget);
    tester.view.physicalSize=const Size(844,390);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-bottom-nav')),findsNothing);
    expect(find.byKey(const ValueKey('mobile-side-nav')),findsOneWidget);
    expect(find.byKey(const ValueKey('mobile-nav-Search')),findsOneWidget);
    expect(find.byKey(const ValueKey('mobile-nav-Pinoy')),findsNothing);
    await history.bookmarks.toggle(MobileTestEngine.film);
    await tester.tap(find.byKey(const ValueKey('mobile-nav-My List')));await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('saved-imdb:tt1234567')),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mobile-nav-Home')));await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Explore platforms'),200,
      scrollable:find.descendant(of:find.byKey(const PageStorageKey('mobile-home')),matching:find.byType(Scrollable)).first);
    expect(find.text('Explore platforms'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('category artwork prefers landscape backdrops and never portrait posters',(){
    const rows=[
      Movie(id:'1',title:'One',poster:'https://example.com/one.jpg'),
      Movie(id:'2',title:'Portrait only',poster:'https://example.com/two.jpg',backdrop:'https://example.com/two.jpg'),
      Movie(id:'3',title:'Landscape',backdrop:'https://example.com/backdrop.jpg'),
      Movie(id:'4',title:'Another',backdrop:'https://example.com/another.jpg'),
    ];
    expect(discoveryBackdrop(rows), 'https://example.com/backdrop.jpg');
    expect(discoveryBackdrop(rows.take(2)),isNull);
    expect(discoveryBackdrop(const []),isNull);
  });
  testWidgets('clearing recent searches removes the entire section',(tester)async{
    SharedPreferences.setMockInitialValues({'isme-mobile-searches':['Example','  ']});
    final prefs=await SharedPreferences.getInstance();
    final engine=MobileTestEngine();addTearDown(engine.dispose);
    await tester.pumpWidget(MaterialApp(theme:cinemaTheme(),home:deviceHome(engine,History.inMemory(prefs))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-nav-Search')));
    await tester.pumpAndSettle();
    expect(find.text('Recent searches'),findsOneWidget);
    expect(find.text('Example'),findsOneWidget);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Recent searches'),findsNothing);
    expect(find.text('Clear'),findsNothing);
    expect(prefs.containsKey('isme-mobile-searches'),isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('movie details keep artwork and play controls stable in both orientations',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final engine=MobileTestEngine();addTearDown(engine.dispose);
    final library=MobileLibrary(History.inMemory(await SharedPreferences.getInstance()));
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(360,780);
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:cinemaTheme(),home:MobileDetails(
      movie:MobileTestEngine.film,engine:engine,library:library)));
    final play=find.widgetWithText(FilledButton,'Watch now');
    final original= tester.getRect(play);
    expect(tester.widget<FilledButton>(play).onPressed,isNotNull);
    await tester.pump(const Duration(milliseconds:300));
    await tester.pumpAndSettle();
    expect(tester.getRect(play),original);
    expect(find.text('Playback unverified'),findsOneWidget);
    expect(engine.availabilityIds,[MobileTestEngine.film.id]);
    tester.view.physicalSize=const Size(780,360);
    await tester.pumpAndSettle();
    expect(find.text('Playback unverified'),findsOneWidget);
    expect(tester.widget<FilledButton>(play).onPressed,isNotNull);
    expect(tester.takeException(),isNull);
  });
  testWidgets('mobile episodes list and season sheet work without TV focus widgets',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final engine=MobileTestEngine();addTearDown(engine.dispose);
    final library=MobileLibrary(History.inMemory(await SharedPreferences.getInstance()));
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:cinemaTheme(),home:MobileDetails(movie:MobileTestEngine.show,engine:engine,library:library)));
    await tester.pumpAndSettle();
    expect(find.text('Pilot 1'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bookmark-toggle')));await tester.pumpAndSettle();
    expect(find.text('Saved'),findsOneWidget);
    expect(library.history.bookmarks.contains(MobileTestEngine.show),isTrue);
    expect(find.text('Copy title'),findsNothing);
    await tester.tap(find.text('Season 1'));await tester.pumpAndSettle();
    await tester.tap(find.text('Season 2'));await tester.pumpAndSettle();
    expect(find.text('Pilot 2'),findsOneWidget);
    await tester.pump(const Duration(milliseconds:300));
    await tester.pumpAndSettle();
    expect(find.text('Limited availability · unverified'),findsOneWidget);
    expect(engine.availabilityIds.last,'imdb:tt1234568:s2:e1');
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('long season name truncates without vertically squeezing Episodes heading',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final engine=LongSeasonMobileTestEngine();addTearDown(engine.dispose);
    final library=MobileLibrary(History.inMemory(await SharedPreferences.getInstance()));
    tester.view.physicalSize=const Size(360,780);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:cinemaTheme(),home:MobileDetails(movie:MobileTestEngine.show,engine:engine,library:library)));
    await tester.pumpAndSettle();
    final heading=find.text('Episodes');
    expect(heading,findsOneWidget);
    final headingSize=tester.getSize(heading);
    expect(headingSize.height,lessThan(40));
    expect(headingSize.width,greaterThan(60));
    final seasonLabel=find.text("Harry Potter and the Philosopher's Stone");
    expect(seasonLabel,findsOneWidget);
    final labelWidget=tester.widget<Text>(seasonLabel);
    expect(labelWidget.maxLines,1);
    expect(labelWidget.overflow,TextOverflow.ellipsis);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class LongSeasonMobileTestEngine extends MobileTestEngine {
  @override Future<List<Season>> seasons(Movie show) async=>const [
    Season(1,"Harry Potter and the Philosopher's Stone"),
    Season(2,'Harry Potter and the Chamber of Secrets'),
  ];
}

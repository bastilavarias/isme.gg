import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg_desktop/catalog.dart';
import 'package:ismegg_desktop/main.dart';
import 'package:ismegg_desktop/cinema_scene.dart';
import 'package:ismegg_desktop/title_page.dart';
import 'package:ismegg_desktop/search_filters.dart';
import 'package:ismegg_desktop/setup_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeCatalog implements DesktopCatalog{
  static const movie=Movie(id:'imdb:tt1234567',title:'Example film',year:'2026',genre:'Action, Drama');
  static const series=Movie(id:'imdb:tt1234568',title:'Series example',year:'2024',type:'Series',genre:'Comedy');
  static const anime=Movie(id:'imdb:tt2560140',title:'Example anime',type:'Anime',genre:'Animation, Action');
  @override Future<List<Movie>> browse(DesktopPage page,{String query=''})async=>
    (page==DesktopPage.movies?[movie]:page==DesktopPage.series?[series]:page==DesktopPage.anime?[anime]:[movie,series])
      .where((m)=>m.title.toLowerCase().contains(query.toLowerCase())).toList();
  @override void close(){}
}
void main(){
  test('catalog validates identity, type, title, and secure artwork',(){
    final items=CinemetaDesktopCatalog.parseMetas([
      {'id':'tt1234567','type':'movie','name':'Example','poster':'http://example.org/image','runtime':'180 min'},
      {'id':'invalid','type':'movie','name':'Invalid'},
      {'id':'tt1234568','type':'series','name':'Series'},
    ],'movie');
    expect(items.single.id,'imdb:tt1234567');
    expect(items.single.poster,isEmpty);
    expect(items.single.runtime,'180 min');
  });
  test('wordmarks and poster variants use real catalog fields',(){
    expect(CinemetaDesktopCatalog.logoFromMeta({'id':'tt1375666','logo':'https://images.metahub.space/logo/medium/tt1375666/img'}),
      'https://images.metahub.space/logo/medium/tt1375666/img');
    expect(CinemetaDesktopCatalog.logoFromMeta({'id':'tt1375666','logo':'http://example.org/logo'}),isEmpty);
    expect(CinemetaDesktopCatalog.desktopPosterUrl('https://images.metahub.space/poster/small/tt1375666/img'),
      'https://images.metahub.space/poster/medium/tt1375666/img');
    expect(CinemetaDesktopCatalog.desktopPosterUrl('https://example.org/poster/small/img'),'https://example.org/poster/small/img');
  });
  test('filters use real genres, years, formats and collection membership',(){
    const rows=[FakeCatalog.movie,FakeCatalog.series];
    expect(const BrowseFilters(genres:{'Action'}).apply(rows),[FakeCatalog.movie]);
    expect(const BrowseFilters(format:'Series',year:'2024').apply(rows),[FakeCatalog.series]);
    expect(const BrowseFilters(collection:'Filipino').apply(rows,filipino:{FakeCatalog.movie.id}),[FakeCatalog.movie]);
    expect(const BrowseFilters(genres:{'Action','Comedy'}).apply(rows),isEmpty);
  });
  testWidgets('Android category navigation and no local file entry points',(tester)async{
    SharedPreferences.setMockInitialValues({desktopSetupKey:true,desktopMotionKey:true});
    final prefs=await SharedPreferences.getInstance();
    tester.view.physicalSize=const Size(1602,870);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(DesktopApp(prefs:prefs,catalog:FakeCatalog()));
    await tester.pumpAndSettle();
    expect(find.text('Is isme.gg getting slower?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    for(final label in ['Home','Search','Movies','TV Series','Anime','K-Drama','My List']){
      expect(find.byTooltip(label),findsWidgets);
    }
    expect(find.byTooltip('Pinoy'),findsNothing);
    expect(find.byTooltip('Open file'),findsNothing);
    await tester.tap(find.byTooltip('Anime').first);
    await tester.pumpAndSettle();
    expect(find.text('Example anime'),findsOneWidget);
    expect(find.text('Example film'),findsNothing);
    await tester.tap(find.byTooltip('TV Series').first);
    await tester.pumpAndSettle();
    expect(find.text('Series example'),findsOneWidget);
    expect(find.text('Example anime'),findsNothing);
    for(final label in ['K-Drama']){
      await tester.tap(find.byTooltip(label).first);
      await tester.pumpAndSettle();
      expect(find.text(label),findsWidgets);
      expect(find.text('Example film'),findsNothing);
    }
    expect(find.byTooltip('Livestream'),findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playback').first);
    await tester.pumpAndSettle();
    expect(find.text('Open local video'),findsNothing);
    expect(find.text('Advanced playback & diagnostics'),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('startup recovery clears metadata but keeps user preferences',(tester)async{
    SharedPreferences.setMockInitialValues({
      'desktop.metadata.v1.test':'cached','desktop.region':'PH',
      'desktop.saved.v1':<String>[],'source.availability.v2':'{}',
    });
    final prefs=await SharedPreferences.getInstance();
    tester.view.physicalSize=const Size(1280,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(DesktopApp(prefs:prefs,catalog:FakeCatalog()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear Local Data'));
    await tester.pumpAndSettle();
    expect(find.text("You're all set!"),findsOneWidget);
    expect(prefs.containsKey('desktop.metadata.v1.test'),isFalse);
    expect(prefs.containsKey('source.availability.v2'),isFalse);
    expect(prefs.getString('desktop.region'),'PH');
    expect(prefs.getStringList('desktop.saved.v1'),isEmpty);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('desktop-sidebar')),findsOneWidget);
  });
  testWidgets('fresh install opens home without setup or credential input',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    tester.view.physicalSize=const Size(1280,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(DesktopApp(prefs:prefs,catalog:FakeCatalog()));
    await tester.pumpAndSettle();
    expect(find.text('Is isme.gg getting slower?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(CinemaScene),findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-sidebar')),findsOneWidget);
    expect(find.text('Start setup'),findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Catalog').first);
    await tester.pumpAndSettle();
    expect(find.text('Availability region'),findsOneWidget);
    expect(find.text('Refresh metadata'),findsOneWidget);
    expect(find.text('Connect TMDB metadata'),findsNothing);
    expect(find.text('Read access token or API key'),findsNothing);
    expect(find.byType(TextField),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('sidebar remains available on cinematic title page, and saved titles survive resize',(tester)async{
    SharedPreferences.setMockInitialValues({desktopSetupKey:true,desktopMotionKey:true});
    final prefs=await SharedPreferences.getInstance();
    tester.view.physicalSize=const Size(1602,870);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(DesktopApp(prefs:prefs,catalog:FakeCatalog()));
    await tester.pumpAndSettle();
    expect(find.text('Is isme.gg getting slower?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(CinemaScene),findsOneWidget);
    await tester.tap(find.descendant(of:find.byType(CinemaScene),matching:find.byTooltip('Add to My List')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('My List').first);
    await tester.pumpAndSettle();
    expect(find.text('Example film'),findsOneWidget);
    expect(prefs.getStringList('desktop.saved.v1'),hasLength(1));
    tester.view.physicalSize=const Size(1041,870);
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
    await tester.tap(find.byType(DesktopPoster).first);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopTitlePage),findsOneWidget);
    expect(find.text('In My List'),findsOneWidget);
    expect(find.text('Overview'),findsNothing);
    expect(find.text('Example film'),findsOneWidget);
    expect(find.byTooltip('Home'),findsOneWidget);
    await tester.tap(find.text('Back to library'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopTitlePage),findsNothing);
  });
}

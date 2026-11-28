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
  @override Future<List<Movie>> browse(DesktopPage page,{String query=''})async=>
    (page==DesktopPage.movies?[movie]:page==DesktopPage.series?[series]:[movie,series])
      .where((m)=>m.title.toLowerCase().contains(query.toLowerCase())).toList();
  @override void close(){}
}
void main(){
  test('catalog validates identity, type, title, and secure artwork',(){
    final items=CinemetaDesktopCatalog.parseMetas([
      {'id':'tt1234567','type':'movie','name':'Example','poster':'http://example.org/image'},
      {'id':'invalid','type':'movie','name':'Invalid'},
      {'id':'tt1234568','type':'series','name':'Series'},
    ],'movie');
    expect(items.single.id,'imdb:tt1234567');
    expect(items.single.poster,isEmpty);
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
  testWidgets('compact setup can go back and persists completion',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    tester.view.physicalSize=const Size(851,741);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(DesktopApp(prefs:prefs,catalog:FakeCatalog()));
    await tester.pump(const Duration(milliseconds:300));
    expect(find.text('Welcome to your cinema'),findsOneWidget);
    await tester.tap(find.text('Start setup'));
    await tester.pump(const Duration(milliseconds:300));
    expect(find.text('Playback setup'),findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds:300));
    await tester.tap(find.byType(SwitchListTile));
    await tester.pump(const Duration(milliseconds:300));
    await tester.tap(find.text('Previous'));
    await tester.pump(const Duration(milliseconds:300));
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds:300));
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,isTrue);
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds:300));
    await tester.tap(find.text('Open isme.gg'));
    await tester.pumpAndSettle();
    expect(prefs.getBool(desktopSetupKey),isTrue);
    expect(find.byType(CinemaScene),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('rail remains available on title tabs, and saved titles survive resize',(tester)async{
    SharedPreferences.setMockInitialValues({desktopSetupKey:true,desktopMotionKey:true});
    final prefs=await SharedPreferences.getInstance();
    tester.view.physicalSize=const Size(1602,870);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(DesktopApp(prefs:prefs,catalog:FakeCatalog()));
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
    await tester.tap(find.text('More like this'));
    await tester.pumpAndSettle();
    expect(find.text('Example film'),findsOneWidget);
    expect(find.byTooltip('Home'),findsOneWidget);
    await tester.tap(find.byTooltip('Back to library'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopTitlePage),findsNothing);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/source_availability.dart';
import 'package:ismegg_desktop/catalog.dart';
import 'package:ismegg_desktop/desktop_style.dart';
import 'package:ismegg_desktop/episode_model.dart';
import 'package:ismegg_desktop/title_history.dart';
import 'package:ismegg_desktop/title_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TitleTestCatalog extends CinemetaDesktopCatalog{
  @override Future<List<DesktopEpisode>> episodes(Movie movie)async=>const [
    DesktopEpisode(0,1,'Special','tt1234568:0:1'),
    DesktopEpisode(1,1,'Pilot','tt1234568:1:1'),
    DesktopEpisode(1,2,'Second episode','tt1234568:1:2'),
    DesktopEpisode(2,1,'New season','tt1234568:2:1'),
  ];
}

void main(){
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // Restore the process-wide cache outside the per-test fake clock.
    await SourceAvailabilityService.shared.check(
      '', () async => throw StateError('Unexpected lookup'), isCurrent: () => false);
  });
  const movie=Movie(id:'imdb:tt1234567',title:'Example film',year:'2026',
    genre:'Action, Drama',description:'A long cinematic synopsis to test the responsive layout.');
  const series=Movie(id:'imdb:tt1234568',title:'Example series',type:'Series',year:'2024',
    description:'A series synopsis.');
  const other=Movie(id:'imdb:tt1234569',title:'Related film',year:'2025');
  late SharedPreferences prefs;
  late TitleTestCatalog catalog;
  setUp(()async{
    SharedPreferences.setMockInitialValues({
      'desktop.resume.imdb:tt1234567:':1200,
      'desktop.duration.imdb:tt1234567:':4800,
      'desktop.lastEpisode.imdb:tt1234568':'tt1234568:2:1',
      'desktop.resume.imdb:tt1234568:tt1234568:2:1':600,
      'desktop.duration.imdb:tt1234568:tt1234568:2:1':2400,
    });
    prefs=await SharedPreferences.getInstance();
    catalog=TitleTestCatalog();
  });
  tearDown(()=>catalog.close());
  Widget page(Movie title,Future<void> Function(String) onPlay,
    {Future<String> Function(String)? availability})=>MaterialApp(
    theme:DesktopStyle.theme(),home:Scaffold(body:DesktopTitlePage(
      movie:title,prefs:prefs,initialSaved:false,playbackAvailable:true,catalog:catalog,
      onSave:()async=>true,onPlay:onPlay,onBack:(){},related:const [other],
      availabilityCheck:availability,
      relatedPoster:(m)=>Text(m.title),
    )));
  void viewport(WidgetTester tester,Size size){
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }
  test('legacy history does not invent a percentage',()async{
    await prefs.remove('desktop.duration.imdb:tt1234567:');
    final value=DesktopWatchProgress.read(prefs,movie.id,'');
    expect(value.elapsed,'20m');
    expect(value.fraction,isNull);
    expect(value.started,isTrue);
  });
  testWidgets('movie hero offers resume and always shows recommendations',(tester)async{
    viewport(tester,const Size(1360,850));
    String? played;
    await tester.pumpWidget(page(movie,(episode)async{played=episode;},
      availability:(episode) async {
        expect(episode,isEmpty);
        return 'found';
      }));
    final play=find.text('Resume');
    final before=tester.getRect(play);
    await tester.pump(const Duration(milliseconds:300));
    await tester.pumpAndSettle();
    expect(find.text('Playback unverified'),findsOneWidget);
    expect(tester.getRect(play),before);
    expect(find.text('Overview'),findsNothing);
    expect(find.text('Resume'),findsOneWidget);
    expect(find.text('Continue from 20m'),findsOneWidget);
    expect(find.text('More like this'),findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value,.25);
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(played,'');
    await tester.tap(find.text('Add to My List'));
    await tester.pumpAndSettle();
    expect(find.text('In My List'),findsOneWidget);
    tester.view.physicalSize=const Size(617,741);
    await tester.pumpAndSettle();
    expect(find.text('Playback unverified'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('series selects saved season and resumes the exact episode',(tester)async{
    viewport(tester,const Size(1100,850));
    String? played;
    final checked=<String>[];
    await tester.pumpWidget(page(series,(episode)async{played=episode;},
      availability:(episode) async {
        checked.add(episode);
        return 'limited';
      }));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds:300));
    await tester.pumpAndSettle();
    expect(find.text('Limited availability · unverified'),findsOneWidget);
    expect(checked,['tt1234568:2:1']);
    expect(find.text('Resume S2 E1'),findsOneWidget);
    expect(find.text('Season 2'),findsOneWidget);
    await tester.tap(find.text('Resume S2 E1'));
    await tester.pumpAndSettle();
    expect(played,'tt1234568:2:1');
    await tester.tap(find.text('Browse episodes'));
    await tester.pumpAndSettle();
    expect(find.text('1. New season'),findsOneWidget);
    expect(find.text('Resume at 10m'),findsOneWidget);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Season 1').last);
    await tester.pumpAndSettle();
    expect(find.text('1. Pilot'),findsOneWidget);
    expect(find.text('2. Second episode'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}

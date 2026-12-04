import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/playback_loading_caption.dart';
import 'package:ismegg/engine.dart';

void main() {
  test('future date survives movie JSON round trip and is compared by calendar day', () {
    final m=Movie.fromJson({'id':'imdb:tt1254207','title':'Fixture',
      'year':'2026','releaseDate':'2026-12-18'});
    final restored=Movie.fromJson(m.toJson());
    expect(restored.releaseDate,'2026-12-18');
    expect(restored.comingSoonAt(DateTime(2026,12,4)),isTrue);
    expect(restored.comingSoonAt(DateTime(2026,12,18)),isFalse);
    expect(const Movie(id:'fixture',title:'Fixture',year:'2027')
      .comingSoonAt(DateTime(2026,12,4)),isTrue);
    expect(const Movie(id:'fixture',title:'Fixture',year:'2026')
      .comingSoonAt(DateTime(2026,12,4)),isFalse);
  });
  testWidgets('shared loading bar renders unknown and measured progress', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(
      child: PlaybackLoadingBar()))));
    final bar=find.byType(LinearProgressIndicator);
    expect(bar,findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(bar).value,isNull);
    expect(tester.getSize(bar).width,240);
    await tester.pump(const Duration(milliseconds:500));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(
      child: PlaybackLoadingBar(progress:.42)))));
    expect(tester.widget<LinearProgressIndicator>(bar).value,.42);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(),isNull);
  });
  testWidgets('shared loading bar fits narrow mobile layouts', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width:160, child: PlaybackLoadingBar())))));
    expect(tester.getSize(find.byType(LinearProgressIndicator)).width,160);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(),isNull);
  });
  test('closing and recovery messages take precedence', () {
    for(final caption in ['Closing playback…','Recovering playback…','Retrying playback…']){
      expect(playbackLoadingCaption(caption,const Duration(seconds:40)),caption);
    }
  });
  testWidgets('loading feedback advances without parent rebuild and cancels timers', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body:
      PlaybackLoadingCaption(caption:'Preparing playback…'))));
    expect(find.text('Preparing playback…'),findsOneWidget);
    await tester.pump(const Duration(seconds:10));
    await tester.pump(const Duration(milliseconds:200));
    expect(find.text('Still preparing your video…'),findsOneWidget);
    await tester.pump(const Duration(seconds:15));
    await tester.pump(const Duration(milliseconds:200));
    expect(find.text('Taking a little longer…'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(),isNull);
  });
}

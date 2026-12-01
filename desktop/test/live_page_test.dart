import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/live_page.dart';
import 'package:ismegg_desktop/sports_catalog.dart';

void main() {
  testWidgets('sports browsing hides diagnostic controls', (tester) async {
    final catalog = SportsCatalog(client:MockClient((_)async=>http.Response('{"events":null}',200)));
    addTearDown(catalog.close);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DesktopLivePage(catalog:catalog))));
    await tester.pumpAndSettle();
    expect(find.text('Advanced playback & diagnostics'),findsNothing);
    expect(find.text('Photo credits'),findsNothing);
    expect(find.text('Play HLS'),findsNothing);
  });

  testWidgets('settings diagnostics preserve direct and peer test modes', (tester) async {
    final selected=<DesktopLiveDemo>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:LivePlaybackDiagnostics(onPlay:selected.add)))));
    final diagnostics=find.text('Advanced playback & diagnostics');
    await tester.ensureVisible(diagnostics);
    await tester.pumpAndSettle();
    await tester.tap(diagnostics);
    await tester.pumpAndSettle();
    expect(find.text('Direct HTTP fallback'), findsOneWidget);
    expect(find.text('Experimental transport'), findsOneWidget);
    expect(find.text('Open authorized HLS / DASH stream'),findsNothing);
    for(final demo in DesktopLiveDemo.values){
      final button=find.byKey(ValueKey('live-${demo.name}'));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
    }
    expect(selected, DesktopLiveDemo.values);
  });

  test('test sources are provider HTTPS manifests', () {
    for (final demo in DesktopLiveDemo.values) {
      final uri = Uri.parse(demo.url);
      expect(uri.scheme, 'https');
      expect(uri.host, 'demo.unified-streaming.com');
      expect(uri.path, endsWith(demo == DesktopLiveDemo.dash ? '.mpd' : '.m3u8'));
    }
  });

  test('custom manifests are direct HTTPS only and not eligible for P2P',(){
    expect(parseAuthorizedLiveManifest('https://example.com/game.m3u8',DesktopLiveDemo.hls),isNotNull);
    expect(parseAuthorizedLiveManifest('https://example.com/game.mpd',DesktopLiveDemo.dash),isNotNull);
    expect(parseAuthorizedLiveManifest('https://example.com/game.m3u8',DesktopLiveDemo.peerHls),isNull);
    expect(parseAuthorizedLiveManifest('http://example.com/game.m3u8',DesktopLiveDemo.hls),isNull);
    expect(parseAuthorizedLiveManifest('https://example.com/game.mpd',DesktopLiveDemo.hls),isNull);
    expect(parseAuthorizedLiveManifest('https://user:pass@example.com/game.m3u8',DesktopLiveDemo.hls),isNull);
  });

  test('schedule parser rejects unrelated leagues and distinguishes reported live from unknown',(){
    final rows={'events':[
      {'idEvent':'12','idLeague':'4387','strEvent':'Example A vs B','strStatus':'LIVE','strTimestamp':'2026-12-01T00:00:00'},
      {'idEvent':'13','idLeague':'4328','strEvent':'Unrelated'},
      {'idEvent':'14','idLeague':'4387','strEvent':'No status'},
    ]};
    final events=SportsCatalog.parseEvents(rows,SportLeague.nba);
    expect(events.length,2);
    expect(events.first.statusLabel,'Live (reported)');
    expect(events.last.statusLabel,'Status unconfirmed');
    expect(events.first.start!.toUtc(),DateTime.utc(2026,12,1));
  });
}

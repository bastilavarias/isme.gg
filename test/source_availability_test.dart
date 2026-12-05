import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/source_availability.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('memoizes and expires negative results, and supports retry', () async {
    var now = DateTime(2026, 12, 4);
    final service = SourceAvailabilityService(persist: false, clock: () => now);
    var calls = 0;
    Future<String> lookup() async { calls++; return 'unavailable'; }
    expect(await service.check('movie', lookup), SourceAvailability.unavailable);
    expect(await service.check('movie', lookup), SourceAvailability.unavailable);
    expect(calls, 1);
    now = now.add(const Duration(minutes: 31));
    await service.check('movie', lookup);
    expect(calls, 2);
    await service.check('movie', lookup, force: true);
    expect(calls, 3);
  });
  test('deduplicates requests and caps simultaneous lookups', () async {
    final service = SourceAvailabilityService(persist: false);
    final first = Completer<String>(), second = Completer<String>();
    var calls = 0;
    final a = service.check('a', () { calls++; return first.future; });
    final same = service.check('a', () async { fail('Duplicate lookup'); });
    final b = service.check('b', () => second.future);
    expect(await service.check('c', () async { fail('Third concurrent lookup'); }), SourceAvailability.unverified);
    first.complete('found'); second.complete('limited');
    expect(await a, SourceAvailability.found);
    expect(await same, SourceAvailability.found);
    expect(await b, SourceAvailability.limited);
    expect(calls, 1);
  });
  test('persistent cleanup preserves unrelated preferences', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'source.availability.v2':'{}','my-list':'saved','device-id':'kept','subtitles':true,
    });
    final prefs=await SharedPreferences.getInstance();
    final service=SourceAvailabilityService();
    await service.clear();
    expect(prefs.containsKey('source.availability.v2'),isFalse);
    expect(prefs.getString('my-list'),'saved');
    expect(prefs.getString('device-id'),'kept');
    expect(prefs.getBool('subtitles'),isTrue);
  });
  test('clearing invalidates cached and in-flight results', () async {
    final service=SourceAvailabilityService(persist:false);
    await service.check('old',()async=>'found');
    final pending=Completer<String>();
    final lookup=service.check('pending',()=>pending.future);
    await service.clear();
    pending.complete('found');
    await lookup;
    expect(await service.check('old',()async=>'unavailable'),SourceAvailability.unavailable);
    expect(await service.check('pending',()async=>'limited'),SourceAvailability.limited);
  });
  test('network failures and unknown responses are not unavailable', () async {
    final service = SourceAvailabilityService(persist: false);
    expect(await service.check('a', () async => throw StateError('network')), SourceAvailability.unverified);
    expect(await service.check('b', () async => 'unexpected'), SourceAvailability.unverified);
  });
  test('cache keeps 150 entries and uses status-specific lifetimes', () async {
    var now = DateTime(2026, 12, 4);
    final service = SourceAvailabilityService(persist: false, clock: () => now);
    for (var i = 0; i < 151; i++) {
      await service.check('movie-$i', () async => 'found');
    }
    expect(await service.check('movie-150', () async => fail('Hot cache')), SourceAvailability.found);
    expect(await service.check('movie-0', () async => 'limited'), SourceAvailability.limited);
    expect(await service.check('error', () async => throw StateError('offline')), SourceAvailability.unverified);
    now = now.add(const Duration(minutes: 2));
    expect(await service.check('error', () async => 'found'), SourceAvailability.found);
    expect(await service.check('movie-0', () async => fail('Limited cache')), SourceAvailability.limited);
    now = now.add(const Duration(minutes: 28));
    expect(await service.check('movie-0', () async => 'found'), SourceAvailability.found);
    now = now.add(const Duration(hours: 5, minutes: 30));
    expect(await service.check('movie-150', () async => 'unavailable'), SourceAvailability.unavailable);
  });

  testWidgets('rapid title, season and episode navigation discards late results', (tester) async {
    final service = SourceAvailabilityService(persist: false);
    final old = Completer<String>();
    final current = Completer<String>();
    final visits = <String>[];
    Widget view(String id, Future<String> result) => MaterialApp(home: Scaffold(body:
      SourceAvailabilityIndicator(mediaKey: id, service: service, allowRetry: false, lookup: () {
        visits.add(id);
        return result;
      })));

    await tester.pumpWidget(view('imdb:tt1254207', old.future));
    await tester.pump(const Duration(milliseconds: 299));
    expect(visits, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    for (var i = 1; i <= 30; i++) {
      await tester.pumpWidget(view('imdb:tt1234567:s${i ~/ 10}:e$i', current.future));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 280));
    expect(visits, ['imdb:tt1254207', 'imdb:tt1234567:s3:e30']);
    old.complete('found');
    await tester.pump();
    expect(find.text('Checking availability…'), findsOneWidget);
    expect(find.text('Playback unverified'), findsNothing);
    current.complete('limited');
    await tester.pumpAndSettle();
    expect(find.text('Limited availability · unverified'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
  });

  testWidgets('five second deadline, fixed height and retry', (tester) async {
    final service = SourceAvailabilityService(persist: false);
    final stalled = Completer<String>();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 175,
      child: SourceAvailabilityIndicator(mediaKey: 'movie', service: service, lookup: () {
        return ++calls == 1 ? stalled.future : Future.value('unavailable');
      })))));
    final indicator = find.byType(SourceAvailabilityIndicator);
    final height = tester.getSize(indicator).height;
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 4699));
    expect(find.text('Checking availability…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Unable to verify availability'), findsOneWidget);
    expect(tester.getSize(indicator).height, height);
    stalled.complete('found');
    await tester.pumpAndSettle();
    expect(find.text('Unable to verify availability'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    expect(find.text('Checking availability…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('No results found'), findsOneWidget);
    expect(tester.getSize(indicator).height, height);
    expect(calls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact loading and result; upcoming never calls lookup', (tester) async {
    final service = SourceAvailabilityService(persist: false);
    final result = Completer<String>();
    var calls = 0;
    Widget view(String key, {bool upcoming = false}) => MaterialApp(home: Scaffold(body:
      SourceAvailabilityIndicator(mediaKey: key, service: service, comingSoon: upcoming,
        lookup: () { calls++; return result.future; })));
    await tester.pumpWidget(view('a'));
    expect(find.text('Checking availability…'), findsOneWidget);
    expect(tester.getSize(find.byType(SourceAvailabilityIndicator)).height, 20);
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pump();
    result.complete('found');
    await tester.pumpAndSettle();
    expect(find.text('Playback unverified'), findsOneWidget);
    await tester.pumpWidget(view('b', upcoming: true));
    expect(find.text('Coming soon'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(calls, 1);
  });
}

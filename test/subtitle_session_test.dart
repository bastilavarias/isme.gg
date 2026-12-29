import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import '../lib/subtitle_session.dart';

String vtt(String text) => 'WEBVTT\n\n00:00:01.000 --> 00:00:05.000\n$text\n\n';

void main() {
  const position = Duration(seconds: 3);

  test('switch preserves active captions while fetching and caches successful tracks', () async {
    final session = SubtitleSession();
    await session.select(session.begin(), 1, (_) async => vtt('English'));
    final delayed = Completer<String>();
    final switching = session.select(session.begin(), 2, (_) => delayed.future);
    expect(session.textAt(position), 'English');
    delayed.complete(vtt('Filipino'));
    expect(await switching, isTrue);
    expect(session.textAt(position), 'Filipino');
    expect(session.textAt(Duration.zero), isEmpty);
    expect(session.textAt(const Duration(seconds: 5)), isEmpty);
    expect(await session.select(session.begin(), 1, (_) async => throw StateError('Unexpected download')), isTrue);
    expect(session.textAt(position), 'English');
  });

  test('late automatic request cannot overwrite a newer manual selection', () async {
    final session = SubtitleSession();
    final delayed = Completer<String>();
    final automatic = session.select(session.begin(), 1, (_) => delayed.future);
    await session.select(session.begin(), 2, (_) async => vtt('Manual'));
    delayed.complete(vtt('Automatic'));
    expect(await automatic, isFalse);
    expect(session.selectedId, 2);
    expect(session.textAt(position), 'Manual');
  });

  test('off and playback reset invalidate pending downloads and cache', () async {
    final session = SubtitleSession();
    await session.select(session.begin(), 1, (_) async => vtt('Old'));
    final delayed = Completer<String>();
    final pending = session.select(session.begin(), 2, (_) => delayed.future);
    expect(session.clear(session.begin()), isTrue);
    delayed.complete(vtt('Late'));
    expect(await pending, isFalse);
    expect(session.textAt(position), isEmpty);
    session.reset();
    await session.select(session.begin(), 1, (_) async => vtt('New media'));
    expect(session.textAt(position), 'New media');
  });

  test('failed selection keeps previous captions', () async {
    final session = SubtitleSession();
    await session.select(session.begin(), 1, (_) async => vtt('Original'));
    await expectLater(session.select(session.begin(), 2, (_) async => throw StateError('Offline')), throwsStateError);
    expect(session.selectedId, 1);
    expect(session.textAt(position), 'Original');
  });

  test('active label changes only after a successful current selection', () async {
    final session = SubtitleSession();
    await session.select(session.begin(), 1, (_) async => vtt('English'), label:'English');
    final delayed = Completer<String>();
    final pending = session.select(session.begin(), 2, (_) => delayed.future, label:'Filipino');
    expect(session.selectedLabel,'English');
    await session.select(session.begin(), 3, (_) async => vtt('French'), label:'French');
    delayed.complete(vtt('Late'));
    expect(await pending,isFalse);
    expect(session.selectedLabel,'French');
    await expectLater(session.select(session.begin(), 4, (_) async => throw StateError('Offline'),label:'Other'),throwsStateError);
    expect(session.selectedLabel,'French');
    expect(session.clear(session.begin()),isTrue);
    expect(session.selectedLabel,isNull);
    await session.select(session.begin(), 1, (_) async => vtt('Cached'),label:'English');
    session.reset();
    expect(session.selectedLabel,isNull);
  });

  test('native caption attachment validates data and suppresses overlay', () async {
    final session = SubtitleSession();
    String? attached;
    expect(await session.select(session.begin(), 1, (_) async => vtt('Native'), label:'English',
      attach:(text) async {attached=text;}), isTrue);
    expect(attached, contains('Native'));
    expect(session.selectedLabel,'English');
    expect(session.textAt(position),isEmpty);
    await expectLater(session.select(session.begin(),2,(_) async => vtt('Failure'),
      attach:(_) async => throw StateError('Decoder rejected subtitle')),throwsStateError);
    expect(session.selectedId,1);
    session.dispose();
  });

  test('compatibility overlay disables embedded cues only after valid text', () async {
    final session=SubtitleSession();
    var disabled=0;
    Future<void> beforeOverlay() async {disabled++;}
    expect(await session.select(session.begin(),1,(_)async=>vtt('External'),beforeOverlay:beforeOverlay),isTrue);
    expect(disabled,1);
    expect(session.textAt(position),'External');
    final pending=Completer<String>();
    final future=session.select(session.begin(),2,(_) => pending.future,beforeOverlay:beforeOverlay);
    session.clear(session.begin());pending.complete(vtt('Stale'));
    expect(await future,isFalse);
    expect(disabled,1);
    session.dispose();
  });

  test('stale subtitle download never attaches to native decoder', () async {
    final session = SubtitleSession();
    final delayed = Completer<String>();
    var attached = false;
    final pending = session.select(session.begin(),1,(_) => delayed.future,
      attach:(_) async {attached=true;});
    session.clear(session.begin());
    delayed.complete(vtt('Stale'));
    expect(await pending,isFalse);
    expect(attached,isFalse);
    session.dispose();
  });

  test('reset during download drops stale response', () async {
    final session = SubtitleSession();
    final delayed = Completer<String>();
    final pending = session.select(session.begin(), 1, (_) => delayed.future);
    session.reset();
    delayed.complete(vtt('Previous movie'));
    expect(await pending, isFalse);
    expect(session.textAt(position), isEmpty);
    expect(session.selectedId, isNull);
  });

  test('offset shifts cue lookup earlier or later and clamps to 30 seconds', () async {
    final session = SubtitleSession();
    await session.select(
      session.begin(),
      1,
      (_) async => 'WEBVTT\n\n00:00:10.000 --> 00:00:14.000\nSynced line\n\n',
    );
    expect(session.hasOverlay, isTrue);
    expect(session.textAt(const Duration(seconds: 9)), isEmpty);
    expect(session.textAt(const Duration(seconds: 10)), 'Synced line');

    // Negative offset makes delayed subtitles appear earlier.
    session.shiftOffset(const Duration(milliseconds: -1000));
    expect(SubtitleSession.formatOffset(session.offset), '-1.0s');
    expect(session.textAt(const Duration(seconds: 9)), 'Synced line');
    expect(session.textAt(const Duration(seconds: 13)), isEmpty);

    // Positive offset delays early subtitles.
    session.setOffset(const Duration(milliseconds: 1500));
    expect(SubtitleSession.formatOffset(session.offset), '+1.5s');
    expect(session.textAt(const Duration(seconds: 10)), isEmpty);
    expect(session.textAt(const Duration(seconds: 12)), 'Synced line');

    // Clamping and safe behavior before 0:00.
    session.setOffset(const Duration(seconds: 90));
    expect(session.offset, SubtitleSession.maxOffset);
    expect(session.textAt(const Duration(seconds: 5)), isEmpty);

    session.setOffset(const Duration(seconds: -90));
    expect(session.offset, -SubtitleSession.maxOffset);

    session.reset();
    expect(session.offset, Duration.zero);
    expect(SubtitleSession.formatOffset(session.offset), '0.0s');
  });
}

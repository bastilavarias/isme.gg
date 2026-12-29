import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:ismegg/player_preferences.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:media_kit/media_kit.dart' show SubtitleTrack;

void main() {
  test('mobile caption sizes increase without changing TV preferences',(){
    expect(captionFontSizeFor(1,tv:false),22);
    expect(captionFontSizeFor(2,tv:false),27.5);
    expect(captionFontSizeFor(3,tv:false),33);
    expect(captionFontSizeFor(1,tv:true),24);
    expect(captionFontSizeFor(1,tv:false,renderScale:.5),44);
    expect(captionFontSizeFor(1,tv:false,renderScale:0),22);
  });
  final subtitles = <Map<String,dynamic>>[
    {'id': 0, 'lang': 'kor'},
    {'id': 1, 'lang': 'eng'},
    {'id': 2, 'lang': 'fil'},
    {'id': 3, 'lang': 'eng'},
  ];
  test('preferred subtitles first, English fallback, no duplicate IDs', () {
    expect(subtitleCandidates(subtitles, 'fil').map((t) => t['id']),
        [2, 1, 3, 0]);
    expect(subtitleCandidates(subtitles, 'missing').map((t) => t['id']),
        [1, 3, 0, 2]);
    expect(subtitleCandidates(subtitles, 'off'), isEmpty);
    expect(subtitleCandidates([], 'eng'), isEmpty);
  });
  test('preferred full embedded track should not be replaced by title-only external match', () {
    expect(preferredEmbeddedSubtitle([SubtitleTrack('1','English forced','eng')],'eng'),isFalse);
    expect(preferredEmbeddedSubtitle([SubtitleTrack('2','English SDH','en-US')],'eng'),isTrue);
    expect(preferredEmbeddedSubtitle([SubtitleTrack('3','Tagalog','tgl')],'fil'),isTrue);
    expect(preferredEmbeddedSubtitle([SubtitleTrack('2','English','eng')],'fil'),isFalse);
    expect(preferredEmbeddedSubtitle([SubtitleTrack.no(),SubtitleTrack.auto()],'eng'),isFalse);
  });
  test('Filipino preference recognizes Tagalog language aliases', () {
    expect(subtitleCandidates([{'id': 1, 'lang': 'eng'}, {'id': 2, 'lang': 'tgl'}], 'fil').first['id'], 2);
  });
  test('audio language aliases and preferred embedded track fallback',(){
    const english=VideoAudioTrack(id:'en',isSelected:true,language:'eng');
    const japanese=VideoAudioTrack(id:'ja',isSelected:false,language:'ja-JP');
    expect(AppPreferences.audioLanguage('Japanese'),'jpn');
    expect(AppPreferences.audioLanguage('ja-JP'),'jpn');
    expect(AppPreferences.audioLanguage('und'),isNull);
    expect(preferredAudioTrack([english,japanese],'jpn')?.id,'ja');
    expect(preferredAudioTrack([english,japanese],'kor')?.id,'en');
    expect(preferredAudioTrack([english,japanese],'auto')?.id,'en');
  });
  test('recommend AAC stereo only in the selected language', () {
    const surround = VideoAudioTrack(id: 'surround', isSelected: true,
        language: 'en', codec: 'ac3', channelCount: 6);
    const dubbed = VideoAudioTrack(id: 'dub', isSelected: false,
        language: 'ko', codec: 'aac', channelCount: 2);
    const stereo = VideoAudioTrack(id: 'stereo', isSelected: false,
        language: 'en', codec: 'mp4a.40.2', channelCount: 2);
    expect(compatibleAudioTrack([surround, dubbed, stereo])?.id, 'stereo');
    expect(compatibleAudioTrack([surround, dubbed])?.id, 'surround');
    expect(compatibleAudioTrack([dubbed]), isNull);
    expect(audioTrackLabel(stereo), contains('Stereo'));
  });
  test('subtitleCandidates prioritizes higher filename-match scores within each language', () {
    final scored = <Map<String, dynamic>>[
      {'id': 0, 'lang': 'eng', 'score': 0},
      {'id': 1, 'lang': 'eng', 'score': 65},
      {'id': 2, 'lang': 'eng', 'score': 20},
      {'id': 3, 'lang': 'fil', 'score': 10},
      {'id': 4, 'lang': 'fil', 'score': 45},
    ];
    expect(subtitleCandidates(scored, 'eng').map((t) => t['id']), [1, 2, 0, 4, 3]);
    expect(subtitleCandidates(scored, 'fil').map((t) => t['id']), [4, 3, 1, 2, 0]);
  });
  test('SubtitleChoiceStore persists per-media track and offset across resume with bounded cache', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await SubtitleChoiceStore.save(
      prefs,
      'imdb:tt1234567:s2:e5',
      embedded: true,
      name: 'English',
      lang: 'eng',
      offsetMs: -500,
    );
    final loaded = SubtitleChoiceStore.load(prefs, 'imdb:tt1234567:s2:e5');
    expect(loaded?['embedded'], isTrue);
    expect(loaded?['name'], 'English');
    expect(loaded?['lang'], 'eng');
    expect(SubtitleChoiceStore.offsetMsOf(loaded), -500);

    await SubtitleChoiceStore.save(prefs, 'imdb:tt1234567:s2:e5', offsetMs: 99999);
    expect(SubtitleChoiceStore.offsetMsOf(SubtitleChoiceStore.load(prefs, 'imdb:tt1234567:s2:e5')), 30000);

    await SubtitleChoiceStore.save(prefs, 'imdb:tt1234567:s2:e5', off: true);
    final offRow = SubtitleChoiceStore.load(prefs, 'imdb:tt1234567:s2:e5');
    expect(offRow?['off'], isTrue);
    expect(SubtitleChoiceStore.offsetMsOf(offRow), 0);

    await SubtitleChoiceStore.clear(prefs, 'imdb:tt1234567:s2:e5');
    expect(SubtitleChoiceStore.load(prefs, 'imdb:tt1234567:s2:e5'), isNull);

    for (var i = 0; i < SubtitleChoiceStore.maxEntries + 5; i++) {
      await SubtitleChoiceStore.save(prefs, 'imdb:tt00000$i', embedded: false, name: 'Sub $i', lang: 'eng');
    }
    expect(SubtitleChoiceStore.load(prefs, 'imdb:tt000000'), isNull);
    expect(SubtitleChoiceStore.load(prefs, 'imdb:tt0000034')?['name'], 'Sub 34');
  });
}

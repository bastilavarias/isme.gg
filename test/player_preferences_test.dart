import 'package:flutter_test/flutter_test.dart';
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
}

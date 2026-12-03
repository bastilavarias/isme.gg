import 'package:flutter_test/flutter_test.dart';
import '../lib/playback_selection.dart';

void main(){
  test('only a ready engine session has an active source',(){
    expect(ActivePlaybackSource.fromState({'status':'buffering','selectedSource':2}),isNull);
    expect(ActivePlaybackSource.fromState({'status':'error','selectedSource':2}),isNull);
  });
  test('actual native selection and filename win over list position and advertised quality',(){
    final source=ActivePlaybackSource.fromState({
      'status':'ready','selectedSource':2,'fileName':'episode.actual.mkv',
      'sources':[
        {'index':2,'name':'Release A','quality':'1080p'},
        {'index':0,'name':'Release B','quality':'4K'},
      ],
    })!;
    expect(source.index,2);
    expect(source.label,'episode.actual.mkv');
    expect(source.details(1280,720),'Video: 1280 × 720\nSource label: 1080p\nepisode.actual.mkv');
  });
  test('missing fields never invent a resolution or selected source',(){
    final source=ActivePlaybackSource.fromState({'status':'ready'})!;
    expect(source.index,isNull);
    expect(source.details(0,0),'File name unavailable');
    expect(playbackResolution(null,1080),isEmpty);
    expect(playbackResolution(double.nan,1080),isEmpty);
  });
  test('subtitle labels describe the applied track',(){
    expect(subtitleTrackLabel({'label':'English','lang':'eng','name':'release.srt'}),'English — release.srt');
    expect(subtitleTrackLabel({'lang':'fil'}),'fil');
    expect(subtitleTrackLabel({}),isEmpty);
  });
}

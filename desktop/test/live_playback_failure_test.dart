import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/live_playback_failure.dart';

void main(){
  test('initial or repeated position does not prove playback',(){
    final progress=LivePlaybackProgress();
    expect(progress.observe(Duration.zero),isFalse);
    expect(progress.observe(Duration.zero),isFalse);
    expect(progress.observe(const Duration(milliseconds:250)),isTrue);
    progress.reset();
    expect(progress.observe(const Duration(hours:1)),isFalse);
    expect(progress.observe(const Duration(hours:1)),isFalse);
    expect(progress.observe(const Duration(hours:1,seconds:1)),isTrue);
  });
  test('error classification reports cause without private URLs',(){
    expect(describeLiveMediaError('HTTP error 403 https://example.test/secret?token=private'),
      'The media request was denied.');
    expect(describeLiveMediaError('connection reset'),'The media connection failed.');
    expect(describeLiveMediaError('Failed to initialize decoder'),'The player reported a codec or decoding error.');
    expect(describeLiveMediaError('unrecognized private error'),'The native media player reported an error.');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/decoder_policy.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main(){
  test('automatic ExoPlayer transport ignores historical experimental preferences',()async{
    SharedPreferences.setMockInitialValues({
      AppPreferences.decoderKey:'cinema',
      AppPreferences.nativeDirectKey:false,
      AppPreferences.fastStartupKey:false,
      AppPreferences.adaptiveBufferingKey:false,
    });
    final prefs=await SharedPreferences.getInstance();
    const transport=DecoderPolicy.androidTransport;
    expect(transport,'direct');
    expect(DecoderPolicy.fastStartupFor(transport),isTrue);
    expect(DecoderPolicy.adaptiveBufferingFor(transport),isTrue);
    expect(DecoderPolicy.fastStartupFor('http'),isFalse);
    expect(DecoderPolicy.adaptiveBufferingFor('http'),isFalse);
    // Preserve historical release-modal preferences without consulting them
    // during live playback.
    expect(prefs.getBool(AppPreferences.nativeDirectKey),isFalse);
    expect(prefs.getString(AppPreferences.decoderKey),'cinema');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/decoder_policy.dart';
import 'package:ismegg/playback_recovery.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main(){
  test('Native Cinema is opt-in and preserves stored compatibility preferences',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    expect(AppPreferences.decoder(prefs),'compatibility');
    await prefs.setString(AppPreferences.decoderKey,'cinema');
    expect(AppPreferences.decoder(prefs),'cinema');
    expect(AppPreferences.nativeDirect(prefs),isTrue);
    expect(AppPreferences.adaptiveBuffering(prefs),isTrue);
  });
  test('fallback occurs once on decoder failure, never on storage or resolver failure',(){
    final policy=DecoderPolicy()..reset('cinema');
    expect(policy.fallback(fault:PlaybackFault.internal,decoderStage:true,attempts:1),isFalse);
    expect(policy.fallback(fault:PlaybackFault.transient,decoderStage:false,attempts:1),isFalse);
    expect(policy.fallback(fault:PlaybackFault.incompatible,decoderStage:true,attempts:3),isFalse);
    expect(policy.native,isTrue);
    expect(policy.fallback(fault:PlaybackFault.incompatible,decoderStage:true,attempts:1),isTrue);
    expect(policy.native,isFalse);
    expect(policy.fallback(fault:PlaybackFault.transient,decoderStage:true,attempts:2),isFalse);
    policy.reset('cinema');
    expect(policy.native,isTrue);
  });
}

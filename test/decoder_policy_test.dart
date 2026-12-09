import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/decoder_policy.dart';
import 'package:ismegg/playback_recovery.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main(){
  test('automatic playback policy ignores historical experimental preferences',()async{
    SharedPreferences.setMockInitialValues({
      AppPreferences.decoderKey:'compatibility',
      AppPreferences.nativeDirectKey:false,
      AppPreferences.fastStartupKey:false,
      AppPreferences.adaptiveBufferingKey:false,
    });
    final prefs=await SharedPreferences.getInstance();
    final policy=DecoderPolicy()..resetAutomatic();
    expect(policy.native,isTrue);
    expect(DecoderPolicy.transportFor(native:policy.native),'http');
    policy.resetAutomatic(compatibilityPreferred:true);
    expect(policy.native,isFalse);
    final transport=DecoderPolicy.transportFor(native:policy.native);
    expect(transport,'direct');
    expect(DecoderPolicy.fastStartupFor(transport),isTrue);
    expect(DecoderPolicy.adaptiveBufferingFor(transport),isTrue);
    expect(DecoderPolicy.fastStartupFor('http'),isFalse);
    expect(DecoderPolicy.adaptiveBufferingFor('http'),isFalse);
    expect(prefs.getBool(AppPreferences.nativeDirectKey),isFalse);
  });
  test('Native Cinema and all acceleration settings default to enabled',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    expect(AppPreferences.decoder(prefs),'cinema');
    expect(AppPreferences.nativeDirect(prefs),isTrue);
    expect(AppPreferences.fastStartup(prefs),isTrue);
    expect(AppPreferences.adaptiveBuffering(prefs),isTrue);
    expect((DecoderPolicy()..reset(AppPreferences.decoder(prefs))).native,isTrue);
    expect(prefs.containsKey(AppPreferences.decoderKey),isFalse);
  });
  test('explicit saved playback choices survive the new defaults',()async{
    SharedPreferences.setMockInitialValues({
      AppPreferences.decoderKey:'compatibility',
      AppPreferences.nativeDirectKey:false,
      AppPreferences.fastStartupKey:false,
      AppPreferences.adaptiveBufferingKey:false,
    });
    final prefs=await SharedPreferences.getInstance();
    expect(AppPreferences.decoder(prefs),'compatibility');
    expect(AppPreferences.nativeDirect(prefs),isFalse);
    expect(AppPreferences.fastStartup(prefs),isFalse);
    expect(AppPreferences.adaptiveBuffering(prefs),isFalse);
    expect((DecoderPolicy()..reset(AppPreferences.decoder(prefs))).native,isFalse);
    await prefs.setString(AppPreferences.decoderKey,'cinema');
    expect(AppPreferences.decoder(prefs),'cinema');
  });
  test('emulators and confirmed session fallback prefer compatibility without changing explicit settings',(){
    final policy=DecoderPolicy()..reset('cinema',emulator:true);
    expect(policy.native,isFalse);
    policy.reset('cinema',emulator:true,explicitCinema:true);
    expect(policy.native,isTrue);
    policy.reset('cinema',compatibilityPreferred:true);
    expect(policy.native,isFalse);
    policy.reset('cinema',compatibilityPreferred:true,explicitCinema:true);
    expect(policy.native,isTrue);
    policy.reset('compatibility',explicitCinema:true);
    expect(policy.native,isFalse);
  });
  test('only confirmed incompatible decoder fallback informs the session preference',(){
    final policy=DecoderPolicy()..reset('cinema');
    expect(policy.fallback(fault:PlaybackFault.incompatible,decoderStage:true,attempts:1),isTrue);
    expect(policy.confirmCompatibilityPlayback(),isTrue);
    expect(policy.confirmCompatibilityPlayback(),isFalse);
    policy.reset('cinema');
    expect(policy.fallback(fault:PlaybackFault.transient,decoderStage:true,attempts:1),isTrue);
    expect(policy.confirmCompatibilityPlayback(),isFalse);
    policy.reset('cinema');
    expect(policy.fallback(fault:PlaybackFault.incompatible,decoderStage:true,attempts:1,remember:false),isTrue);
    expect(policy.confirmCompatibilityPlayback(),isFalse);
  });
  test('fallback occurs once on decoder failure, never on storage or resolver failure',(){
    final policy=DecoderPolicy()..reset('cinema');
    expect(policy.fallback(fault:PlaybackFault.internal,decoderStage:true,attempts:1),isFalse);
    expect(policy.fallback(fault:PlaybackFault.transient,decoderStage:false,attempts:1),isFalse);
    expect(policy.fallback(fault:PlaybackFault.incompatible,decoderStage:true,attempts:RecoveryBudget.maxTotalAttempts),isFalse);
    expect(policy.native,isTrue);
    expect(policy.fallback(fault:PlaybackFault.incompatible,decoderStage:true,attempts:1),isTrue);
    expect(policy.native,isFalse);
    expect(policy.fallback(fault:PlaybackFault.transient,decoderStage:true,attempts:2),isFalse);
    policy.reset('cinema');
    expect(policy.native,isTrue);
  });
}

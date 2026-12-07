import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/mobile_playback_lifecycle.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main(){
  test('mobile retains playback intent during focus loss and backgrounding',(){
    for(final state in [AppLifecycleState.resumed,AppLifecycleState.inactive,
      AppLifecycleState.hidden,AppLifecycleState.paused]){
      expect(pauseForLifecycle(state,tv:false),isFalse);
    }
    expect(pauseForLifecycle(AppLifecycleState.detached,tv:false),isTrue);
  });
  test('TV preserves original lifecycle behavior',(){
    for(final state in AppLifecycleState.values){
      expect(pauseForLifecycle(state,tv:true),state!=AppLifecycleState.resumed);
    }
  });
  test('visibility does not mean playback is paused',(){
    expect(playbackVisible(AppLifecycleState.inactive),isTrue);
    expect(playbackVisible(AppLifecycleState.paused),isFalse);
    expect(playbackVisible(AppLifecycleState.hidden),isFalse);
  });
  test('picture in picture is opt-in and preserves saved choices',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    expect(AppPreferences.pictureInPicture(prefs),isFalse);
    await prefs.setBool(AppPreferences.pictureInPictureKey,true);
    expect(AppPreferences.pictureInPicture(prefs),isTrue);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/playback_device_profile.dart';

void main(){
  test('device profiles protect constrained devices and retain native on capable hardware',(){
    PlaybackDeviceProfile profile(int ram,{bool tv=false,bool low=false,bool emulator=false,bool pressure=false}) =>
      PlaybackDeviceProfile.choose(tv:tv,lowRam:low,ramMiB:ram,emulator:emulator,memoryPressure:pressure);
    expect(profile(2048,tv:true).cacheMiB,16);
    expect(profile(2048,tv:true).preferCompatibility,isTrue);
    expect(profile(4096,tv:true).cacheMiB,32);
    expect(profile(8192).cacheMiB,64);
    expect(profile(8192,pressure:true).cacheMiB,16);
    expect(profile(8192,low:true).preferCompatibility,isTrue);
    expect(profile(8192,emulator:true).preferCompatibility,isTrue);
    expect(profile(0,tv:true).cacheMiB,16);
    expect(profile(0).cacheMiB,32);
  });
}

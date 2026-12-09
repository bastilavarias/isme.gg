import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/playback_core.dart';
import 'package:ismegg/playback_recovery.dart';

void main(){
  final rows=<Map<String,dynamic>>[
    {'index':0,'downloadKey':'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:0','quality':'1080p','seeders':0,'bytes':1000},
    {'index':1,'downloadKey':'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:0','quality':'720p','seeders':20,'bytes':500},
    {'index':2,'downloadKey':'cccccccccccccccccccccccccccccccccccccccc:0','quality':'1080p','seeders':10,'bytes':800},
  ];
  test('common progress clock resets on pause and records first forward advance',(){
    final clock=PlaybackProgress();final start=DateTime(2026);
    clock.reset(Duration.zero,now:start);
    expect(clock.observe(const Duration(seconds:1),playing:true,now:start.add(const Duration(seconds:1))),isTrue);
    expect(clock.observe(const Duration(seconds:1),playing:true,now:start.add(const Duration(seconds:42))),isFalse);
    expect(clock.stalledFor(now:start.add(const Duration(seconds:42))),const Duration(seconds:41));
    clock.observe(const Duration(seconds:1),playing:false,now:start.add(const Duration(seconds:42)));
    expect(clock.stalledFor(now:start.add(const Duration(seconds:42))),Duration.zero);
  });
  test('common recovery respects health, exact source and explicit resolution',(){
    final core=PlaybackCore();
    core.recovery.record(0);
    expect(core.next(rows:rows,current:0,fault:PlaybackFault.transient,manualSource:false),1);
    expect(core.next(rows:rows,current:0,fault:PlaybackFault.transient,manualSource:false,quality:'1080p'),2);
    expect(core.next(rows:rows,current:0,fault:PlaybackFault.incompatible,manualSource:true),isNull);
    expect(core.next(rows:rows,current:0,fault:PlaybackFault.internal,manualSource:false),isNull);
    core.record(rows,2,successful:true);
    expect(core.next(rows:rows,current:0,fault:PlaybackFault.transient,manualSource:false),2);
    expect(core.nextForStorage(rows:rows,current:0,availableBytes:600,manualSource:false),1);
  });
}

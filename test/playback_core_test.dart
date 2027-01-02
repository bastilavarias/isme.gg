import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/playback_core.dart';
import 'package:ismegg/playback_recovery.dart';
import 'package:ismegg/media_identity.dart';

void main(){
  final rows=<Map<String,dynamic>>[
    {'index':0,'downloadKey':'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:0','quality':'1080p','seeders':0,'bytes':1000},
    {'index':1,'downloadKey':'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:0','quality':'720p','seeders':20,'bytes':500},
    {'index':2,'downloadKey':'cccccccccccccccccccccccccccccccccccccccc:0','quality':'1080p','seeders':10,'bytes':800},
  ];
  test('identity rejection is scoped to the immutable source key in one player',(){
    final core=PlaybackCore();
    core.rejectIdentity(rows,0);
    expect(core.identityRejected(rows,0),isTrue);
    expect(core.rank(rows).map((r)=>r['index']),isNot(contains(0)));
    final reordered=[{...rows[0],'index':7},{...rows[1],'index':0}];
    expect(core.identityRejected(reordered,7),isTrue);
    expect(core.identityRejected(reordered,0),isFalse);
    expect(core.rank(reordered).map((r)=>r['index']),[0]);
    core.recovery.reset();
    expect(core.identityRejected(rows,0),isTrue);
    expect(PlaybackCore().identityRejected(rows,0),isFalse);
  });
  test('switchBadSource quarantines current source, prefers same quality, then falls back',(){
    final core=PlaybackCore();
    // Current is index 0 (1080p); next 1080p is index 2.
    final first=core.switchBadSource(rows:rows,current:0,quality:'1080p');
    expect(first,2);
    expect(core.badSourceRejected(rows,0),isTrue);
    expect(core.rank(rows).map((r)=>r['index']),isNot(contains(0)));
    // Flagging index 2 exhausts 1080p, so it falls back to index 1 (720p).
    final second=core.switchBadSource(rows:rows,current:2,quality:'1080p');
    expect(second,1);
    expect(core.badSourceRejected(rows,2),isTrue);
    // Flagging the last remaining source returns null cleanly.
    expect(core.switchBadSource(rows:rows,current:1,quality:'1080p'),isNull);
    expect(core.rank(rows),isEmpty);
    // Quarantining is scoped to the current player session.
    expect(PlaybackCore().badSourceRejected(rows,0),isFalse);
  });
  test('known duration rejection can recover once per eligible candidate, without accepting wrong media',(){
    final core=PlaybackCore();
    const expected=Duration(minutes:173);
    final decoded={0:const Duration(minutes:86),1:const Duration(minutes:173)};
    core.recovery.record(0);
    expect(MediaIdentity.runtimeRejection(expected,decoded[0]!),isNotNull);
    expect(core.next(rows:rows,current:0,fault:PlaybackFault.rejectedCandidate,manualSource:false),isNull);
    expect(core.rejectIdentity(rows,0),isTrue);
    expect(core.next(rows:rows,current:0,fault:PlaybackFault.internal,manualSource:false),isNull);
    expect(core.next(rows:rows,current:0,fault:PlaybackFault.rejectedCandidate,manualSource:true),isNull);
    final next=core.next(rows:rows,current:0,fault:PlaybackFault.rejectedCandidate,manualSource:false);
    expect(next,1);
    core.recovery.record(next!);
    expect(MediaIdentity.runtimeRejection(expected,decoded[next]!),isNull);
    expect(core.identityRejected(rows,0),isTrue);
  });
  test('rejected candidate recovery stops at budget and refuses ambiguous keys',(){
    final core=PlaybackCore();
    core.recovery.record(0);
    expect(core.rejectIdentity(rows,0),isTrue);
    expect(core.next(rows:[rows[0]],current:0,fault:PlaybackFault.rejectedCandidate,manualSource:false),isNull);
    final duplicate=[rows[0],rows[1],{...rows[1],'index':2}];
    expect(core.rejectIdentity(duplicate,1),isFalse);
    expect(core.next(rows:duplicate,current:0,fault:PlaybackFault.rejectedCandidate,manualSource:false),isNull);
    core.recovery.record(1);
    core.rejectIdentity(rows,1);
    core.recovery.record(2);
    core.rejectIdentity(rows,2);
    expect(core.next(rows:rows,current:2,fault:PlaybackFault.rejectedCandidate,manualSource:false),isNull);
  });
  group('native candidate metadata rejection',(){
    Map<String,dynamic> state()=>{'id':'imdb:tt1234567','generation':12,'imdbId':'tt1234567',
      'status':'error','failureStage':'metadata-validation','failureType':'CandidateIdentityFailure',
      'selectedSource':0,'error':'Movie file identity unverified','sources':rows};
    PlaybackFailure? reject(PlaybackCore core,Map<String,dynamic> value,{String? key,bool manualMagnet=false})=>
      core.rejectMetadataCandidate(value,mediaId:'imdb:tt1234567',generation:12,index:0,
        requestedKey:key,manualMagnet:manualMagnet);
    test('unverified first candidate quarantines key and recovers to another',(){
      final core=PlaybackCore();
      core.recovery.record(0);
      final failure=reject(core,state())!;
      expect(failure.kind,PlaybackFault.rejectedCandidate);
      expect(runtimeFailureMessage(failure),contains('Unable to verify'));
      expect(core.identityRejected(rows,0),isTrue);
      expect(core.next(rows:rows,current:0,fault:failure.kind,manualSource:false),1);
      expect(core.next(rows:rows,current:0,fault:failure.kind,manualSource:true),isNull);
      expect(core.rank(rows,quality:'1080p').map((r)=>r['index']),[2]);
    });
    test('only explicit typed movie file rejection reasons are recoverable',(){
      for(final reason in ['Movie file identity unverified','Movie release year mismatch',
        'Movie file index unavailable','Movie file could not be identified unambiguously']){
        expect(reject(PlaybackCore(),{...state(),'error':reason}),isNotNull);
      }
      // A raw reason is fatal until a validated, typed candidate is quarantined.
      for(final reason in ['Movie file identity unverified','Movie release year mismatch',
        'Movie file index unavailable','Movie file could not be identified unambiguously']){
        expect(classifyPlaybackError(reason),PlaybackFault.internal);
      }
      for(final reason in ['Unsafe torrent file path','Playback session mismatch','Episode identity mismatch',
        'Not enough free device storage for playback','Movie file identity unverified extra text']){
        expect(reject(PlaybackCore(),{...state(),'error':reason}),isNull);
      }
    });
    test('rejects stale sessions, mismatched IDs, duplicate keys and untyped errors',(){
      for(final patch in <Map<String,dynamic>>[
        {'id':'imdb:tt7654321'},{'imdbId':'tt7654321'},{'generation':13},
        {'selectedSource':1},{'status':'ready'},{'failureStage':'loading'},
        {'failureType':'IOException'},{'sources':[]},
        {'sources':[rows[0],{...rows[0],'index':1}]},
        {'sources':[rows[0],{...rows[1],'index':0}]},
      ]){
        final core=PlaybackCore();
        expect(reject(core,{...state(),...patch}),isNull);
        expect(core.identityRejected(rows,0),isFalse);
      }
      expect(reject(PlaybackCore(),state(),key:rows[1]['downloadKey'] as String),isNull);
      expect(reject(PlaybackCore(),state(),manualMagnet:true),isNull);
      expect(PlaybackCore().rejectMetadataCandidate(state(),mediaId:'imdb:tt1234567:s1:e2',
        generation:12,index:0,requestedKey:null,manualMagnet:false),isNull);
    });
    test('three typed rejections exhaust budget without retrying rejected keys',(){
      final core=PlaybackCore();
      for(var i=0;i<3;i++){
        core.recovery.record(i);
        final failure=core.rejectMetadataCandidate({...state(),'selectedSource':i},
          mediaId:'imdb:tt1234567',generation:12,index:i,
          requestedKey:rows[i]['downloadKey'] as String,manualMagnet:false);
        expect(failure?.kind,PlaybackFault.rejectedCandidate);
      }
      expect(core.rank(rows),isEmpty);
      expect(core.next(rows:rows,current:2,fault:PlaybackFault.rejectedCandidate,manualSource:false),isNull);
    });
  });
  test('common progress clock resets on pause and records first forward advance',(){
    final clock=PlaybackProgress();final start=DateTime(2026);
    clock.reset(Duration.zero,now:start);
    expect(clock.observe(const Duration(seconds:1),playing:true,now:start.add(const Duration(seconds:1))),isTrue);
    expect(clock.observe(const Duration(seconds:1),playing:true,now:start.add(const Duration(seconds:42))),isFalse);
    expect(clock.stalledFor(now:start.add(const Duration(seconds:42))),const Duration(seconds:41));
    clock.observe(const Duration(seconds:1),playing:false,now:start.add(const Duration(seconds:42)));
    expect(clock.stalledFor(now:start.add(const Duration(seconds:42))),Duration.zero);
  });
  test('source health requires sustained progress and resets on buffering, pause and jumps',(){
    final continuity=PlaybackContinuity();
    bool sample(int seconds,{bool playing=true,bool buffering=false})=>
      continuity.observe(Duration(seconds:seconds),playing:playing,buffering:buffering);
    for(var i=0;i<7;i++){expect(sample(2),isFalse);}
    expect(sample(2,buffering:true),isFalse);
    expect(sample(30),isFalse);
    expect(sample(2,playing:false),isFalse);
    for(var i=0;i<7;i++){expect(sample(2),isFalse);}
    expect(sample(2),isTrue);
    continuity.reset();
    expect(sample(2),isFalse);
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

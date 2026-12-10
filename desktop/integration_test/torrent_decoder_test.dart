import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:ismegg/offline_transport.dart';
import 'package:ismegg/media_identity.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:ismegg_desktop/automatic_subtitles.dart';
import 'package:ismegg_desktop/native_engine.dart';

Future<void> waitFor(bool Function() check,String what,{int seconds=25})async{
  final clock=Stopwatch()..start();
  while(!check()){
    if(clock.elapsed>Duration(seconds:seconds))throw StateError('Timed out: $what');
    await Future<void>.delayed(const Duration(milliseconds:100));
  }
}
void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  testWidgets('Decode real loopback torrent, seek and switch tracks',(tester)async{
    final target=Platform.environment['ISME_SMOKE_ENGINE_DIR'];
    if(target==null||target.isEmpty)throw StateError('ISME_SMOKE_ENGINE_DIR is required');
    final sep=Platform.pathSeparator;
    final cp=Platform.isWindows?';':':';
    final java='$target${sep}runtime${sep}bin${sep}java.exe';
    final dll='$target${sep}native${sep}lib${sep}x86_64${sep}libtorrent4j.dll';
    final child=await Process.start(java,[
      '-Dlibtorrent4j.jni.path=$dll','-cp',
      '$target${sep}test-classes$cp$target${sep}classes$cp$target${sep}dependency${sep}*',
      'gg.isme.desktop.DecoderFixtureServer',
    ]);
    final fixtureErrors=child.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((line){
      // Test fixture only: redact capability tokens, even from unexpected native output.
      debugPrint('Fixture: ${line.replaceAll(RegExp(r"[0-9a-fA-F]{64}"),"[redacted]")}');
    });
    final client=http.Client();
    final player=Player();
    final controller=VideoController(player);
    final automatic=AutomaticSubtitles.forPlayer(player);
    try{
      final line=await child.stdout.transform(utf8.decoder).transform(const LineSplitter()).first
        .timeout(const Duration(seconds:35));
      final info=jsonDecode(line) as Map<String,dynamic>;
      final origin=Uri(scheme:'http',host:'127.0.0.1',port:info['port'] as int);
      final headers={'x-isme-token':info['token'] as String};
      final nativeClock = Stopwatch()..start();
      final response=await client.post(origin.resolve('/api/start'),
        headers:{...headers,'content-type':'application/json'},
        body:jsonEncode({'id':'decoder-fixture','title':'Generated test','magnet':info['magnet']}))
        .timeout(const Duration(seconds:10));
      expect(response.statusCode,200);
      Map<String,dynamic> state={};
      final clock=Stopwatch()..start();
      String readiness()=>['status','peers','progress','downloadSpeed','failureStage','failureType']
        .map((key)=>'$key=${state[key]}').join(', ');
      String? previous;
      while(state['status']!='ready'){
        if(clock.elapsed>const Duration(seconds:55))throw StateError('Torrent did not become ready: ${readiness()}');
        final status=await client.get(origin.resolve('/api/state'),headers:headers)
          .timeout(const Duration(seconds:10));
        state=jsonDecode(status.body) as Map<String,dynamic>;
        final summary=readiness();
        if(summary!=previous){debugPrint('Fixture readiness: $summary');previous=summary;}
        if(state['status']=='error')throw StateError('Fixture torrent failed: $summary');
        await Future<void>.delayed(const Duration(milliseconds:150));
      }
      nativeClock.stop();
      final timing=state['timing'] as Map<String,dynamic>;
      expect(timing['candidateResolvedMs'],greaterThanOrEqualTo(0));
      expect(timing['retirementWaitMs'],greaterThanOrEqualTo(0));
      expect(timing['resolvedMs'],greaterThanOrEqualTo(timing['candidateResolvedMs']));
      expect(timing['metadataMs'],greaterThanOrEqualTo(timing['resolvedMs']));
      final downloadEngine = DesktopNativeEngine();
      try {
        await downloadEngine.connect();
        await downloadEngine.request('/api/start', body: {
          'id': 'offline-fixture', 'title': 'Generated test', 'magnet': info['magnet']
        });
        Map<String, dynamic> download = {};
        final deadline = Stopwatch()..start();
        while (download['status'] != 'ready') {
          if (deadline.elapsed > const Duration(seconds: 30) || download['status'] == 'error') {
            fail('Independent native download worker did not become ready.');
          }
          download = await downloadEngine.request('/api/state');
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        final metadata = offlineReady(download);
        expect(metadata.bytes, 2763);
        final stream = download['streamUrl'] as String;
        final range = OfflineRangeReader(client, Uri.parse(downloadEngine.streamUri(stream).origin),
          downloadEngine.headers, stream);
        final bytes = await range.read(0, metadata.bytes - 1, metadata.bytes);
        expect(bytes.take(4), [0x1a, 0x45, 0xdf, 0xa3]);
      } finally {
        await downloadEngine.close();
      }
      final stillStreaming = await client.get(origin.resolve('/api/state'), headers: headers);
      expect((jsonDecode(stillStreaming.body) as Map<String, dynamic>)['status'], 'ready');
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:Video(controller:controller))));
      await tester.pump();
      final decoderClock = Stopwatch()..start();
      await player.open(Media(origin.resolve(state['streamUrl'] as String).toString(),httpHeaders:headers),play:false)
        .timeout(const Duration(seconds:30));
      automatic.start();
      await waitFor(()=>player.state.duration.inMilliseconds>=3500,'video duration');
      // The generated clip is intentionally unrelated to a synthetic
      // feature-length catalog entry. Exercise the guard with real decoder
      // metadata while paused; no third-party video or discovery is involved.
      expect(player.state.playing,isFalse);
      expect(MediaIdentity.runtimeRejection(const Duration(minutes:173),player.state.duration),
        'Movie runtime mismatch');
      expect(MediaIdentity.runtimeRejection(const Duration(seconds:4),player.state.duration),isNull);
      debugPrint('Fixture timing: native ready ${nativeClock.elapsedMilliseconds} ms, decoder metadata ${decoderClock.elapsedMilliseconds} ms');
      await waitFor(()=>player.state.tracks.audio.where((t)=>t.id!='auto'&&t.id!='no').length>=2&&
        player.state.tracks.subtitle.any((t)=>t.id!='auto'&&t.id!='no'),'embedded tracks');
      final audios=player.state.tracks.audio.where((t)=>t.id!='auto'&&t.id!='no').toList();
      final subs=player.state.tracks.subtitle.where((t)=>t.id!='auto'&&t.id!='no').toList();
      await player.setAudioTrack(audios.last);
      await waitFor(()=>player.state.track.audio.id==audios.last.id,'alternate audio');
      await waitFor(()=>player.state.track.subtitle.id==subs.first.id,'automatic subtitle selection');
      await automatic.selectExternal(SubtitleTrack.data(
        'WEBVTT\n\n00:00:00.000 --> 00:00:03.900\nOriginal external test caption.\n',title:'English',language:'eng'));
      await player.seek(const Duration(seconds:2));
      await waitFor(()=>player.state.position.inMilliseconds>=1500,'seek');
      final progressClock = Stopwatch()..start();
      await player.play();
      await waitFor(()=>player.state.subtitle.any((line)=>line.contains('Original external test caption.')),'external subtitle text rendered');
      await waitFor(()=>player.state.position.inMilliseconds>=2500,'playback progression');
      debugPrint('Fixture timing: play request to 500 ms progression ${progressClock.elapsedMilliseconds} ms');
      await tester.pump();
      await automatic.select('no');
      await waitFor(()=>player.state.track.subtitle.id=='no','disable subtitles');
      await waitFor(()=>player.state.completed,'end of video',seconds:15);
    }finally{
      try{await automatic.dispose();await player.dispose().timeout(const Duration(seconds:10));}catch(_){}
      client.close();
      try{await child.stdin.close().timeout(const Duration(seconds:3));}catch(_){}
      try{await child.exitCode.timeout(const Duration(seconds:10));}on TimeoutException{child.kill();}
      await fixtureErrors.cancel();
    }
  },timeout:const Timeout(Duration(minutes:3)));
}

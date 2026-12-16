import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:ismegg/features/music/music_queue.dart';
import 'package:ismegg/features/music/now_playing_page.dart';
import 'package:ismegg/features/music/native_music_controller.dart';
import 'package:ismegg/features/music/local_audio_page.dart';

void main(){
  test('audio URI guard rejects unrelated hosts and insecure URLs',(){
    expect(validMusicAudioUri(Uri.parse('https://rr1.googlevideo.com/videoplayback')),isTrue);
    for(final url in ['http://rr1.googlevideo.com/videoplayback','https://googlevideo.com.evil.test/a',
      'https://evil.test/a','https://user@googlevideo.com/a','https://googlevideo.com:444/a']){
      expect(validMusicAudioUri(Uri.parse(url)),isFalse);
    }
  });
  test('audio resolution failures distinguish access denial and network timeouts',(){
    expect(musicResolutionErrorCode(StateError('HTTP 403')), 'AUDIO_ACCESS_DENIED');
    expect(musicResolutionErrorCode(StateError('Forbidden')), 'AUDIO_ACCESS_DENIED');
    expect(musicResolutionErrorCode(TimeoutException('timeout')), 'AUDIO_TIMEOUT');
    expect(musicResolutionErrorCode(StateError('Other error')), 'AUDIO_RESOLUTION_FAILED');
  });
  testWidgets('Selected track starts native audio, retains square artwork, and route pop does not stop playback',(tester)async{
    const channel=MethodChannel('gg.isme/stream_music');
    final calls=<String>[];
    final items=const [MusicTrack('W4mhDURYxYc','First song',channel:'Artist'),MusicTrack('M7lc1UVf-VE','Second song')];
    final queue=MusicQueue(items,0,source:'Test playlist');
    final state=<String,dynamic>{'phase':'stopped'};
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel,(call)async{
      calls.add(call.method=='command'?'command:${call.arguments['action']}':call.method);
      switch(call.method){
        case 'start':
          final request=jsonDecode(call.arguments['queue'] as String) as Map;
          expect(request['value'],items.first.id);
          state.addAll({'phase':'playing','source':'Test playlist','queue':items.map((t)=>t.saved).toList(),
            'index':0,'position':10000,'duration':180000});return null;
        case 'state':return state;
        case 'command':
          if(call.arguments['action']=='next')state['index']=1;
          if(call.arguments['action']=='toggle')state['phase']='paused';
          return null;
      }
      return null;
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(channel,null));
    final controller=NativeMusicController();
    addTearDown(controller.dispose);
    await tester.binding.setSurfaceSize(const Size(390,844));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:MusicNowPlayingPage(queue:queue,controller:controller)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:800));
    await tester.pump();
    expect(calls,contains('start'));
    expect(find.byType(WebViewWidget),findsNothing);
    final cover=find.byKey(const ValueKey('music-square-artwork'));
    final size=tester.getSize(cover);
    expect(size.width,size.height);
    expect(find.text('First song'),findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Next track'));
    await tester.tap(find.byTooltip('Next track'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:800));
    expect(calls,contains('command:next'));
    expect(find.text('Second song'),findsOneWidget);
    expect(tester.getSize(cover),size);
    expect(find.byType(WebViewWidget),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(calls,isNot(contains('command:stop')));
    controller.stopObserving();
  });

  testWidgets('Local audio controls use the independent service channel',(tester)async{
    const channel=MethodChannel('gg.isme/local_music');
    final calls=<String>[];
    var phase='stopped';
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel,(call)async{
      calls.add(call.method);
      switch(call.method){
        case 'state':return {'phase':phase,'title':'Example.mp3','position':0,'duration':100000};
        case 'pick':phase='playing';return true;
        case 'pause':phase='paused';return true;
        case 'stop':phase='stopped';return true;
        default:return true;
      }
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(channel,null));
    await tester.binding.setSurfaceSize(const Size(390,844));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:const MusicLocalAudioPage()));
    await tester.pump();
    await tester.tap(find.byTooltip('Choose audio file'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:550));
    expect(calls,contains('pick'));
    expect(find.byTooltip('Pause'),findsOneWidget);
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:550));
    expect(calls,contains('pause'));
    expect(find.byTooltip('Play'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(calls,contains('stop'));
  });
}

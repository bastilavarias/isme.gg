import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:ismegg/features/music/music_queue.dart';
import 'package:ismegg/features/music/now_playing_page.dart';
import 'package:ismegg/features/music/local_audio_page.dart';
import 'music_playback_session_test.dart' show FakeMusicPlayer;

void main(){
  testWidgets('Now Playing opens with artwork and never creates a hidden video player',(tester)async{
    await tester.binding.setSurfaceSize(const Size(390,844));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:MusicNowPlayingPage(
      queue:MusicQueue(const [MusicTrack('W4mhDURYxYc','Example song',channel:'Example artist')],0),
      origin:'https://gg.isme.test',startImmediately:false,
    )));
    await tester.pump();
    expect(find.byType(WebViewWidget),findsNothing);
    expect(find.byType(Image),findsOneWidget);
    expect(find.text('Example song'),findsOneWidget);
    expect(find.byTooltip('Play video'),findsOneWidget);
    expect(find.text('Local audio'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Queue and track options open as sheets without creating a hidden player',(tester)async{
    await tester.binding.setSurfaceSize(const Size(390,844));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:MusicNowPlayingPage(
      queue:MusicQueue(const [MusicTrack('W4mhDURYxYc','First song'),MusicTrack('M7lc1UVf-VE','Second song')],0,source:'Test playlist'),
      origin:'https://gg.isme.test',startImmediately:false,
    )));
    await tester.pump();
    await tester.ensureVisible(find.byTooltip('Open queue'));
    await tester.tap(find.byTooltip('Open queue'));
    await tester.pumpAndSettle();
    expect(find.text('Playing Test playlist'),findsOneWidget);
    expect(find.text('Next from Test playlist'),findsOneWidget);
    expect(find.text('Second song'),findsOneWidget);
    expect(find.text('Shuffle'),findsOneWidget);
    expect(find.byType(WebViewWidget),findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Track options'));
    await tester.pumpAndSettle();
    expect(find.text('Add to playlist'),findsOneWidget);
    expect(find.text('Share link'),findsOneWidget);
    expect(find.byType(WebViewWidget),findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Opening a selected track and pressing Next request playback immediately',(tester)async{
    final ports=<FakeMusicPlayer>[];
    await tester.binding.setSurfaceSize(const Size(390,844));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:MusicNowPlayingPage(
      queue:MusicQueue(const [MusicTrack('W4mhDURYxYc','First song'),MusicTrack('M7lc1UVf-VE','Second song')],0),
      origin:'https://gg.isme.test',
      playerFactory:(){final p=FakeMusicPlayer();ports.add(p);return p;},
    )));
    await tester.pumpAndSettle();
    expect(ports.single.commands,contains('prepare:W4mhDURYxYc:true'));
    await tester.ensureVisible(find.byTooltip('Next track'));
    await tester.tap(find.byTooltip('Next track'));
    await tester.pumpAndSettle();
    expect(ports.length,2);
    expect(ports.last.commands,contains('prepare:M7lc1UVf-VE:true'));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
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

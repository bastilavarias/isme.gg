import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/player_buffering.dart';
import 'package:ismegg/minimal_playback_loading.dart';
import 'package:video_player/video_player.dart';

VideoPlayerValue sample({int position=0,bool playing=true,bool buffering=false,bool completed=false,String? error})=>
  VideoPlayerValue(duration:const Duration(minutes:2),position:Duration(milliseconds:position),
    isInitialized:true,isPlaying:playing,isBuffering:buffering,isCompleted:completed,errorDescription:error);

void main(){
  test('initialized compatibility decoder remains loading until playback advances',(){
    final gate=PlayerStartupGate(const Duration(seconds:30));
    bool show(VideoPlayerValue v)=>gate.show(value:v,wantsPlayback:true,foreground:true,
      frameRendered:false,waitingForFrame:false);
    expect(show(sample(position:30000)),isTrue);
    expect(show(sample(position:30000,buffering:true)),isTrue);
    expect(show(sample(position:30200)),isFalse);
    expect(show(sample(position:30200,buffering:true)),isTrue);
    expect(show(sample(position:30200)),isFalse);
  });
  test('native decoder waits for first rendered frame, not audio or clock progress',(){
    final gate=PlayerStartupGate(Duration.zero);
    expect(gate.show(value:sample(position:200),wantsPlayback:true,foreground:true,
      frameRendered:false,waitingForFrame:true),isTrue);
    expect(gate.show(value:sample(position:200),wantsPlayback:true,foreground:true,
      frameRendered:true,waitingForFrame:false),isFalse);
  });
  test('early first frame does not hide loading while playback remains at zero',(){
    final gate=PlayerStartupGate(Duration.zero);
    bool show(int position,{bool stalled=false})=>gate.show(value:sample(position:position),
      wantsPlayback:true,foreground:true,frameRendered:true,waitingForFrame:false,clockStalled:stalled);
    expect(show(0),isTrue);
    expect(show(50),isTrue);
    expect(show(50),isTrue);
    expect(show(150),isFalse);
    expect(show(150,stalled:true),isTrue);
    expect(show(300),isFalse);
  });
  test('missing native frame event falls back to observed progress',(){
    final gate=PlayerStartupGate(Duration.zero);
    expect(gate.show(value:sample(position:200),wantsPlayback:true,foreground:true,
      frameRendered:false,waitingForFrame:true),isTrue);
    expect(gate.show(value:sample(position:200),wantsPlayback:true,foreground:true,
      frameRendered:false,waitingForFrame:false),isFalse);
  });
  test('pause, background, completion and error suppress the spinner',(){
    final gate=PlayerStartupGate(Duration.zero);
    bool show(VideoPlayerValue v,{bool wants=true,bool foreground=true})=>gate.show(value:v,
      wantsPlayback:wants,foreground:foreground,frameRendered:false,waitingForFrame:true);
    expect(show(sample(buffering:true),wants:false),isFalse);
    expect(show(sample(buffering:true),foreground:false),isFalse);
    expect(show(sample(completed:true)),isFalse);
    expect(show(sample(error:'decoder error')),isFalse);
    expect(show(sample()),isTrue);
  });
  testWidgets('custom loader follows the unchanged startup and buffering gate',(tester)async{
    Future<void> render(VideoPlayerValue value,{bool wants=true,bool foreground=true})async{
      await tester.pumpWidget(MaterialApp(home:MediaQuery(
        data:const MediaQueryData(disableAnimations:true),child:Scaffold(body:
          PlayerBufferingIndicator(value:value,initialPosition:Duration.zero,
            wantsPlayback:wants,foreground:foreground,frameRendered:true,waitingForFrame:false,
            loadingContent:const MinimalPlaybackLoading(caption:'Buffering playback…',peerCaption:'1 peer connected'))))));
      await tester.pumpAndSettle();
    }
    await render(sample());
    expect(find.byType(MinimalPlaybackLoading),findsOneWidget);
    await render(sample(position:200));
    expect(find.byType(MinimalPlaybackLoading),findsNothing);
    await render(sample(position:200,buffering:true));
    expect(find.text('1 peer connected'),findsOneWidget);
    await render(sample(position:200,buffering:true),foreground:false);
    expect(find.byType(MinimalPlaybackLoading),findsNothing);
    await render(sample(position:200,buffering:true),wants:false);
    expect(find.byType(MinimalPlaybackLoading),findsNothing);
  });
  testWidgets('player spinner is independent, nonblocking, and resets on decoder replacement',(tester)async{
    Future<void> render(VideoPlayerValue value,{Key key=const ValueKey(1),bool frame=false,bool wants=true})async{
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:Stack(fit:StackFit.expand,children:[
        PlayerBufferingIndicator(key:key,value:value,initialPosition:Duration.zero,
          wantsPlayback:wants,foreground:true,frameRendered:frame,waitingForFrame:false),
      ]))));
      await tester.pump();
    }
    await render(sample());
    expect(find.byType(CircularProgressIndicator),findsOneWidget);
    expect(find.ancestor(of:find.byType(CircularProgressIndicator),matching:find.byType(IgnorePointer)),findsWidgets);
    await render(sample(position:200));
    expect(find.byType(CircularProgressIndicator),findsNothing);
    await render(sample(position:200,buffering:true));
    expect(find.byType(CircularProgressIndicator),findsOneWidget);
    await render(sample(position:200,buffering:true),wants:false);
    expect(find.byType(CircularProgressIndicator),findsNothing);
    await render(sample(),key:const ValueKey(2));
    expect(find.byType(CircularProgressIndicator),findsOneWidget);
    await render(sample(),key:const ValueKey(2),frame:true);
    expect(find.byType(CircularProgressIndicator),findsOneWidget);
    await render(sample(position:200),key:const ValueKey(2),frame:true);
    expect(find.byType(CircularProgressIndicator),findsNothing);
  });
}

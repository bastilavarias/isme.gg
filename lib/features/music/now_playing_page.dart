import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'music_queue.dart';
import 'music_playback_provider.dart';
import 'youtube_music_player.dart';

/// A route-scoped session. Provider teardown never affects the cinema engine.
class MusicNowPlayingPage extends StatelessWidget {
  final MusicQueue queue;
  final String origin;
  const MusicNowPlayingPage({super.key,required this.queue,required this.origin});
  @override Widget build(BuildContext context)=>ProviderScope(
    overrides:[musicPlayerFactoryProvider.overrideWithValue(()=>IframeMusicPlayer(origin))],
    child:_MusicPlayerPage(queue:queue),
  );
}

class _MusicPlayerPage extends ConsumerStatefulWidget {
  final MusicQueue queue;
  const _MusicPlayerPage({required this.queue});
  @override ConsumerState<_MusicPlayerPage> createState()=>_MusicPlayerPageState();
}

class _MusicPlayerPageState extends ConsumerState<_MusicPlayerPage> with WidgetsBindingObserver {
  late final MusicPlaybackSession session;
  @override void initState(){
    super.initState();
    session=ref.read(musicPlaybackProvider(widget.queue));
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!mounted)return;
      if(WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed){unawaited(session.start());}
      else{session.suspend();}
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state!=AppLifecycleState.resumed)session.suspend();
  }
  @override void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    session.suspend(notify:false);
    super.dispose();
  }
  String _time(Duration d)=>'${d.inMinutes}:${(d.inSeconds%60).toString().padLeft(2,'0')}';
  String _label(MusicPhase phase)=>switch(phase){
    MusicPhase.loading=>'Loading YouTube…',MusicPhase.ready=>'Ready · tap play',
    MusicPhase.playing=>'Playing',MusicPhase.paused=>'Paused',MusicPhase.buffering=>'Buffering…',
    MusicPhase.ended=>'Finished',MusicPhase.error=>'Unavailable',MusicPhase.suspended=>'Playback stopped',
  };
  @override Widget build(BuildContext context){
    ref.watch(musicPlaybackProvider(widget.queue));
    if(ModalRoute.of(context)?.isCurrent==false){
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)session.suspend();});
    }
    return ListenableBuilder(listenable:session,builder:(context,_){
      final player=session.player;
      final duration=session.duration.inMilliseconds;
      final position=session.position.inMilliseconds.clamp(0,math.max(0,duration));
      return Scaffold(
        appBar:AppBar(title:const Text('Now playing')),
        body:SafeArea(child:LayoutBuilder(builder:(context,box){
          // The embed is fixed and fully visible; the queue alone scrolls.
          if(box.maxWidth<200||box.maxHeight<260){
            WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)session.suspend();});
            return const Center(child:Text('Expand the window to play YouTube.'));
          }
          final embedHeight=math.max(200.0,math.min(box.maxWidth*9/16,box.maxHeight*0.42));
          final showPlayer=player is IframeMusicPlayer && session.phase!=MusicPhase.suspended;
          return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            SizedBox(height:embedHeight,child:showPlayer?
              WebViewWidget(key:ObjectKey(player),controller:player.controller.webViewController):
              ColoredBox(color:Colors.black,child:Center(child:Text(_label(session.phase))))),
            Expanded(child:ListView(padding:const EdgeInsets.all(16),children:[
              Text(session.track.label,maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.titleLarge),
              const Text('YouTube · foreground playback'),
              const SizedBox(height:8),
              Text(session.error??_label(session.phase),style:TextStyle(color:session.error==null?null:Theme.of(context).colorScheme.error)),
              if(session.phase==MusicPhase.loading||session.phase==MusicPhase.buffering)const LinearProgressIndicator(),
              if(session.phase==MusicPhase.suspended)
                OutlinedButton(onPressed:()=>unawaited(session.resume()),child:const Text('Resume player'))
              else if(session.phase==MusicPhase.error)
                OutlinedButton(onPressed:()=>unawaited(session.retry()),child:const Text('Retry')),
              Slider(value:position.toDouble(),max:math.max(1,duration).toDouble(),
                onChanged:session.canControl&&duration>0?(v)=>unawaited(session.seek(Duration(milliseconds:v.round()))):null),
              Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(_time(session.position)),Text(_time(session.duration))]),
              Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                IconButton(tooltip:'Previous track',onPressed:session.canPrevious?()=>unawaited(session.previous()):null,icon:const Icon(Icons.skip_previous)),
                IconButton.filled(tooltip:session.phase==MusicPhase.playing?'Pause':'Play',onPressed:session.canControl?()=>unawaited(session.toggle()):null,
                  icon:Icon(session.phase==MusicPhase.playing?Icons.pause:Icons.play_arrow)),
                IconButton(tooltip:'Next track',onPressed:session.canNext?()=>unawaited(session.next()):null,icon:const Icon(Icons.skip_next)),
              ]),
              const SizedBox(height:12),
              Text('Queue · ${session.index+1} of ${session.queue.tracks.length}',style:Theme.of(context).textTheme.titleMedium),
              for(var i=0;i<session.queue.tracks.length;i++)
                ListTile(contentPadding:EdgeInsets.zero,selected:i==session.index,
                  leading:Icon(i==session.index?Icons.equalizer:Icons.music_note),
                  title:Text(session.queue.tracks[i].label,maxLines:1,overflow:TextOverflow.ellipsis),
                  onTap:()=>unawaited(session.select(i))),
              const Text('Playback, ads and availability are provided by YouTube.'),
            ])),
          ]);
        })),
      );
    });
  }
}

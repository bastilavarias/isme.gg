import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/playback_mascot.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'native_engine.dart';

class DesktopStreamPlayer extends StatefulWidget {
  final Movie movie;
  final SharedPreferences prefs;
  final String episode;
  const DesktopStreamPlayer({super.key,required this.movie,required this.prefs,this.episode=''});
  @override State<DesktopStreamPlayer> createState()=>_DesktopStreamPlayerState();
}
class _DesktopStreamPlayerState extends State<DesktopStreamPlayer>{
  late final Player player;
  late final VideoController video;
  DesktopNativeEngine? engine;
  Timer? poll;
  StreamSubscription<Duration>? progress;
  StreamSubscription<String>? errors;
  bool ready=false,polling=false,opening=false;
  int source=0,generation=0;
  String status='resolving';
  String message='Finding a compatible source';
  List<dynamic> sources=[];
  int peers=0,percent=0;
  int lastSaved=0;
  String get resumeKey=>'desktop.resume.${widget.movie.id}:${widget.episode}';
  @override void initState(){
    super.initState();
    player=Player();video=VideoController(player);
    errors=player.stream.error.listen((_){
      if(mounted&&ready&&!opening)unawaited(fail(generation,'Playback failed. Try another source.'));
    });
    progress=player.stream.position.listen((position){
      if(!ready||(position.inSeconds-lastSaved).abs()<10)return;
      lastSaved=position.inSeconds;
      unawaited(saveResume());
    });
    unawaited(begin(0));
  }
  Future<void> saveResume()async{
    final prefs=widget.prefs;
    final movie=widget.movie;
    final key=resumeKey;
    final episode=widget.episode;
    final position=lastSaved;
    final length=player.state.duration.inSeconds;
    try{
      final finished=length>0&&position>=length-((length*.05).round().clamp(1,30));
      await prefs.setInt(key,finished?0:position);
      final rows=prefs.getStringList('desktop.watched.v1')??[];
      final encoded=jsonEncode(movie.toJson());
      final remaining=rows.where((row){
        try{return (jsonDecode(row) as Map)['id']!=movie.id;}catch(_){return false;}
      });
      await prefs.setStringList('desktop.watched.v1',[
        if(!finished&&position>0)encoded,...remaining
      ].take(30).toList());
      if(episode.isNotEmpty&&!finished)await prefs.setString('desktop.lastEpisode.${movie.id}',episode);
    }catch(_){/* Playback must remain usable if local preferences fail. */}
  }
  // A failed playback must release the torrent, not keep downloading behind the retry screen.
  Future<void> fail(int gen,String reason)async{
    if(!mounted||gen!=generation)return;
    final failureGen=++generation;
    poll?.cancel();
    final wasReady=ready;
    if(wasReady)lastSaved=player.state.position.inSeconds;
    setState((){ready=false;opening=true;status='error';message=reason;});
    if(wasReady)await saveResume();
    if(!mounted||failureGen!=generation)return;
    final current=engine;
    try{
      await player.stop().timeout(const Duration(seconds:5));
      if(current!=null&&current.connected)await current.request('/api/stop',body:{});
      else if(current!=null){engine=null;await current.close();}
    }catch(_){
      if(identical(engine,current))engine=null;
      await current?.close();
    }finally{
      if(mounted&&failureGen==generation)setState(()=>opening=false);
    }
  }
  Future<void> begin(int index)async{
    if(opening)return;
    final gen=++generation;
    poll?.cancel();
    if(ready){
      lastSaved=player.state.position.inSeconds;
      unawaited(saveResume());
    }
    setState((){source=index;ready=false;opening=true;status='resolving';
      message='Finding a compatible source';peers=0;percent=0;});
    try{
      await player.stop().timeout(const Duration(seconds:8));
      if(!mounted||gen!=generation)return;
      if(engine!=null&&!engine!.connected){
        final old=engine;engine=null;await old?.close();
      }
      if(!mounted||gen!=generation)return;
      if(engine==null){
        final current=DesktopNativeEngine();engine=current;
        await current.connect();
      }
      if(!mounted||gen!=generation)return;
      final current=engine!;
      await current.request('/api/start',body:{'id':widget.movie.id,'title':widget.movie.title,
        'source':index,'episode':widget.episode});
      if(!mounted||gen!=generation)return;
      final started=Stopwatch()..start();
      // One request at a time; no overlapping Timer callbacks during source changes.
      while(mounted&&gen==generation){
        final state=await current.request('/api/state');
        if(!mounted||gen!=generation)return;
        final phase=state['status']?.toString()??'loading';
        setState((){
          status=phase;message=state['message']?.toString()??'Preparing playback';
          if(state['sources'] is List&&(state['sources'] as List).isNotEmpty)sources=state['sources'] as List;
          peers=(state['peers'] as num?)?.toInt()??0;
          percent=((state['progress'] as num?)?.toInt()??0).clamp(0,100).toInt();
        });
        if(phase=='error'||phase=='idle'){
          await fail(gen,state['error']?.toString()??'Source stopped. Try another source.');
          return;
        }
        if(started.elapsed>const Duration(minutes:2)){
          await fail(gen,'This source did not provide data in time. Retry or choose another.');
          return;
        }
        if(phase=='ready'&&state['streamUrl'] is String){
          final uri=current.streamUri(state['streamUrl'] as String);
          await player.open(Media(uri.toString(),httpHeaders:current.headers),play:false)
            .timeout(const Duration(seconds:45));
          if(!mounted||gen!=generation)return;
          final resume=widget.prefs.getInt(resumeKey)??0;
          if(resume>0)await player.seek(Duration(seconds:resume)).timeout(const Duration(seconds:15));
          if(!mounted||gen!=generation)return;
          lastSaved=resume;
          await player.play().timeout(const Duration(seconds:10));
          if(!mounted||gen!=generation)return;
          setState(()=>ready=true);
          monitor(gen,current);
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds:500));
      }
    }catch(_){
      if(mounted&&gen==generation)await fail(gen,
        'Could not start playback. Check the native engine or try another source.');
    }finally{
      if(mounted&&gen==generation)setState(()=>opening=false);
    }
  }
  void monitor(int gen,DesktopNativeEngine current){
    poll=Timer.periodic(const Duration(seconds:2),(_)async{
      if(polling||!mounted||gen!=generation||!ready)return;
      polling=true;
      try{
        final state=await current.request('/api/state');
        if(!mounted||gen!=generation)return;
        if(state['status']!='ready'){
          await fail(gen,state['error']?.toString()??'The torrent session stopped.');
        }
      }catch(_){
        if(mounted&&gen==generation)await fail(gen,'Connection to the native engine was lost.');
      }finally{polling=false;}
    });
  }
  @override void dispose(){
    generation++;poll?.cancel();
    if(ready){lastSaved=player.state.position.inSeconds;unawaited(saveResume());}
    unawaited(progress?.cancel());unawaited(errors?.cancel());
    final current=engine;engine=null;
    // Stop the sidecar even if media_kit takes too long to dispose.
    unawaited(()async{
      try{await player.dispose().timeout(const Duration(seconds:8));}
      catch(_){}
      finally{await current?.close();}
    }());
    super.dispose();
  }
  IsmePlaybackPose get pose=>switch(status){
    'resolving'=>IsmePlaybackPose.finding,
    'loading'=>IsmePlaybackPose.connecting,
    'buffering'=>IsmePlaybackPose.buffering,
    'error'=>IsmePlaybackPose.failed,
    _=>IsmePlaybackPose.starting,
  };
  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:CinemaColors.black,
    appBar:AppBar(backgroundColor:CinemaColors.black,title:Text(widget.movie.title),
      actions:[if(sources.length>1)PopupMenuButton<int>(tooltip:'Choose source',enabled:!opening,onSelected:(i)=>unawaited(begin(i)),
        itemBuilder:(_)=>List.generate(sources.length,(i){
          final row=sources[i];
          final name=row is Map?row['name']?.toString()??'Source ${i+1}':'Source ${i+1}';
          return PopupMenuItem(value:i,child:SizedBox(width:300,child:Text(name,maxLines:2,overflow:TextOverflow.ellipsis)));
        }))]),
    body:ready?Video(controller:video):Center(child:SingleChildScrollView(child:Padding(
      padding:const EdgeInsets.all(32),child:Column(mainAxisSize:MainAxisSize.min,children:[
        PlaybackMascot(pose:pose,size:160),
        const SizedBox(height:20),
        Text(message,textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleLarge),
        if(status!='error')...[
          const SizedBox(height:18),SizedBox(width:240,child:LinearProgressIndicator(
            value:percent>0?percent/100:null)),
          const SizedBox(height:12),Text('$peers peers',style:const TextStyle(color:CinemaColors.muted)),
        ],
        if(status=='error')...[
          const SizedBox(height:16),
          FilledButton(onPressed:opening?null:()=>unawaited(begin(source)),child:const Text('Retry')),
          if(source+1<sources.length)TextButton(onPressed:opening?null:()=>unawaited(begin(source+1)),child:const Text('Try next source')),
        ],
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Back to library')),
      ])))));
}

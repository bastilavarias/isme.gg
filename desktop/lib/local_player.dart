import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/offline_player_loading.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'playback_tracks.dart';
import 'playback_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'automatic_subtitles.dart';
import 'external_subtitles.dart';

/// Plays only the local file explicitly selected by the user.
class DesktopLocalPlayer extends StatefulWidget {
  final String path,title;
  final String? resumeKey;
  final SharedPreferences? prefs;
  const DesktopLocalPlayer({super.key,required this.path,this.prefs,this.title='Local playback',this.resumeKey});
  @override State<DesktopLocalPlayer> createState()=>_DesktopLocalPlayerState();
}
class _DesktopLocalPlayerState extends State<DesktopLocalPlayer>{
  late final Player player;
  late final AutomaticSubtitles subtitles;
  late final ExternalSubtitleSession externalSubtitles;
  late final VideoController controller;
  StreamSubscription<String>? errors;
  StreamSubscription<Duration>? progress;
  StreamSubscription<bool>? completion;
  Timer? hide;
  String? error;
  bool opening=true,controls=true,zoom=false,closing=false;
  int lastSaved=-1;
  @override void initState(){
    super.initState();
    player=Player();
    subtitles=AutomaticSubtitles.forPlayer(player);
    externalSubtitles=ExternalSubtitleSession(ExternalSubtitleService(),subtitles);
    controller=VideoController(player);
    errors=player.stream.error.listen((message){
      if(mounted&&!closing)setState(()=>error='Playback failed. Check the video format and file.');
    });
    progress=player.stream.position.listen((_)=>saveResume());
    completion=player.stream.completed.listen((done){if(done)saveResume(force:true);});
    unawaited(start());
  }
  Future<void> start()async{
    try{
      if(!await File(widget.path).exists())throw StateError('File missing');
      if(!mounted||closing)return;
      await player.open(Media(Uri.file(widget.path,windows:Platform.isWindows).toString()),play:false);
      if(!mounted||closing)return;
      final key=widget.resumeKey;
      final saved=Duration(milliseconds:key==null?0:widget.prefs?.getInt(key)??0);
      if(saved>Duration.zero){
        // libmpv can publish duration shortly after open returns.
        final clock=Stopwatch()..start();
        while(mounted&&!closing&&player.state.duration==Duration.zero&&clock.elapsed< const Duration(seconds:2)){
          await Future<void>.delayed(const Duration(milliseconds:50));
        }
        if(!mounted||closing)return;
        if(saved<player.state.duration-const Duration(seconds:10))await player.seek(saved);
      }
      if(!mounted||closing)return;
      subtitles.start(language:widget.prefs==null?'auto':DesktopPlaybackPreferences.language(widget.prefs!));
      // No network subtitle discovery: local/embedded tracks remain available.
      externalSubtitles.start('');
      await player.play();
      if(mounted&&!closing)showControls();
    }catch(_){
      if(mounted&&!closing)setState(()=>error='Could not open this video.');
    }finally{
      if(mounted&&!closing)setState(()=>opening=false);
    }
  }
  void saveResume({bool force=false}){
    final key=widget.resumeKey,prefs=widget.prefs;
    final state=player.state;
    if(opening||error!=null||key==null||prefs==null||state.duration<=Duration.zero)return;
    final position=state.completed||state.position>=state.duration-const Duration(seconds:5)?0:state.position.inMilliseconds;
    if(!force&&(lastSaved-position).abs()<10000)return;
    lastSaved=position;
    unawaited(prefs.setInt(key,position).then<void>((_){}).catchError((Object _){}));
  }
  void showControls(){
    if(!mounted||closing)return;
    hide?.cancel();
    if(!controls)setState(()=>controls=true);
    hide=Timer(const Duration(seconds:4),(){
      if(mounted&&!closing&&player.state.playing)setState(()=>controls=false);
    });
  }
  @override void dispose(){
    closing=true;hide?.cancel();saveResume(force:true);
    externalSubtitles.dispose();
    unawaited(errors?.cancel());
    unawaited(progress?.cancel());
    unawaited(completion?.cancel());
    unawaited(()async{
      try{await subtitles.dispose().timeout(const Duration(seconds:3));}catch(_){}
      try{await player.dispose().timeout(const Duration(seconds:8));}catch(_){}
    }());
    super.dispose();
  }
  @override Widget build(BuildContext context)=>Scaffold(backgroundColor:Colors.black,
    body:MouseRegion(onHover:(_)=>showControls(),child:Stack(fit:StackFit.expand,children:[
      if(error==null)Video(controller:controller,fit:zoom?BoxFit.cover:BoxFit.contain,
        wakelock:widget.prefs==null||DesktopPlaybackPreferences.awake(widget.prefs!),
        subtitleViewConfiguration:widget.prefs==null?const SubtitleViewConfiguration():DesktopPlaybackPreferences.subtitles(widget.prefs!)),
      if(opening||error!=null)ColoredBox(color:Colors.black,child:OfflinePlayerLoading(
        failed:error!=null,caption:error??'Opening downloaded video…')),
      if(controls||opening||error!=null)Positioned(top:0,left:0,right:0,child:Container(
        decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
          colors:[Colors.black87,Colors.transparent])),
        child:SafeArea(bottom:false,child:Row(children:[
          IconButton(tooltip:'Back',onPressed:()=>Navigator.of(context).pop(),icon:const Icon(Icons.arrow_back,color:Colors.white)),
          Expanded(child:Text(widget.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w600))),
          const Text('OFFLINE',style:TextStyle(color:CinemaColors.accent,fontSize:12)),
          if(!opening&&error==null)...[
            PlaybackTrackMenu(player:player,subtitles:false),
            DesktopSubtitleButton(player:player,session:externalSubtitles),
            IconButton(tooltip:zoom?'Fit video':'Zoom to fill',onPressed:(){setState(()=>zoom=!zoom);showControls();},
              icon:Icon(zoom?Icons.fit_screen:Icons.aspect_ratio,color:Colors.white)),
          ],
          const SizedBox(width:8),
        ])))),
    ])),
  );
}

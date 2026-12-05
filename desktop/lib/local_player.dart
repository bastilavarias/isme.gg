import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'playback_tracks.dart';
import 'playback_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'automatic_subtitles.dart';
import 'external_subtitles.dart';

/// Plays only the local file explicitly selected by the user.
class DesktopLocalPlayer extends StatefulWidget {
  final String path;
  final SharedPreferences? prefs;
  const DesktopLocalPlayer({super.key,required this.path,this.prefs});
  @override State<DesktopLocalPlayer> createState()=>_DesktopLocalPlayerState();
}
class _DesktopLocalPlayerState extends State<DesktopLocalPlayer>{
  late final Player player;
  late final AutomaticSubtitles subtitles;
  late final AutomaticAudio audio;
  late final ExternalSubtitleSession externalSubtitles;
  late final VideoController controller;
  StreamSubscription<String>? errors;
  String? error;
  bool opening=true;
  @override void initState(){
    super.initState();
    player=Player();
    subtitles=AutomaticSubtitles.forPlayer(player);
    audio=AutomaticAudio(player);
    externalSubtitles=ExternalSubtitleSession(ExternalSubtitleService(),subtitles);
    controller=VideoController(player);
    errors=player.stream.error.listen((message){
      if(mounted)setState(()=>error='Playback failed. Check the video format and file.');
    });
    unawaited(start());
  }
  Future<void> start()async{
    try{
      if(!await File(widget.path).exists())throw StateError('File missing');
      if(!mounted)return;
      await player.open(Media(Uri.file(widget.path,windows:Platform.isWindows).toString()));
      if(mounted)audio.start(widget.prefs==null?'auto':AppPreferences.audio(widget.prefs!));
      if(mounted){
        subtitles.start(language:widget.prefs==null?'auto':DesktopPlaybackPreferences.language(widget.prefs!));
        externalSubtitles.start('');
      }
    }catch(_){
      if(mounted)setState(()=>error='Could not open this video.');
    }finally{
      if(mounted)setState(()=>opening=false);
    }
  }
  @override void dispose(){
    externalSubtitles.dispose();
    unawaited(errors?.cancel());
    unawaited(()async{
      try{await Future.wait([subtitles.dispose(),audio.dispose()]).timeout(const Duration(seconds:3));}catch(_){}
      try{await player.dispose().timeout(const Duration(seconds:8));}catch(_){}
    }());
    super.dispose();
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Local playback'),actions:[if(!opening&&error==null)...[
      PlaybackTrackMenu(player:player,subtitles:false,automaticAudio:audio),DesktopSubtitleButton(player:player,session:externalSubtitles),
    ]]),
    body:Stack(fit:StackFit.expand,children:[
      Video(controller:controller,wakelock:widget.prefs==null||DesktopPlaybackPreferences.awake(widget.prefs!),
        subtitleViewConfiguration:widget.prefs==null?const SubtitleViewConfiguration():DesktopPlaybackPreferences.subtitles(widget.prefs!)),
      if(opening&&error==null)const Center(child:CircularProgressIndicator()),
      if(error!=null)Center(child:Card(child:Padding(
        padding:const EdgeInsets.all(24),child:Text(error!)))),
    ]),
  );
}

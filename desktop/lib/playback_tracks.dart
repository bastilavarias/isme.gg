import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'automatic_subtitles.dart';
import 'package:ismegg/app_preferences.dart';

/// Select embedded audio after track discovery, without delaying playback or
/// replacing a manual selection when the decoder publishes another track list.
class AutomaticAudio {
  AutomaticAudio(this.player){
    _subscription=player.stream.tracks.listen((_)=>_schedule());
  }
  final Player player;
  late final StreamSubscription<Tracks> _subscription;
  Future<void> _tail=Future.value();
  Timer? _timer;
  int _generation=0;
  bool _active=false,_disposed=false,_manual=false;
  String _language='auto';
  String? _applied;
  static AudioTrack? preferred(List<AudioTrack> tracks,String language)=>
    language=='auto'?null:tracks.where((t)=>t.id!='auto'&&t.id!='no'&&
      AppPreferences.audioLanguage(t.language)==language).firstOrNull;
  void start(String language){
    if(_disposed)return;
    _generation++;_active=true;_manual=false;_applied=null;_language=language;_schedule();
  }
  void _schedule(){
    if(!_active||_disposed||_manual||_language=='auto')return;
    _timer?.cancel();
    _timer=Timer(const Duration(milliseconds:120),(){
      final gen=_generation;
      unawaited(_enqueue(gen,()async{
        if(!_active||_manual)return;
        final match=preferred(player.state.tracks.audio,_language);
        if(match==null||match.id==_applied)return;
        if(player.state.track.audio.id!=match.id)await player.setAudioTrack(match);
        if(gen==_generation)_applied=match.id;
      }).catchError((Object _){}));
    });
  }
  Future<void> _enqueue(int gen,Future<void> Function() action){
    final task=_tail.then((_)async{if(!_disposed&&gen==_generation)await action();});
    _tail=task.then<void>((_) {},onError:(Object _,StackTrace __){});
    return task;
  }
  Future<void> select(String id)async{
    if(!_active||_disposed)return;
    _timer?.cancel();
    final gen=++_generation;
    _manual=id!='auto';_applied=null;
    await _enqueue(gen,()async{
      final track=id=='auto'?AudioTrack.auto():id=='no'?AudioTrack.no():
        player.state.tracks.audio.where((t)=>t.id==id).firstOrNull;
      if(track!=null)await player.setAudioTrack(track);
    });
    if(id=='auto'&&gen==_generation)_schedule();
  }
  Future<void> stop(){
    _generation++;_active=false;_timer?.cancel();_applied=null;return _tail;
  }
  Future<void> dispose()async{
    _disposed=true;final drained=stop();await _subscription.cancel();await drained;
  }
}

/// Expose the decoder's actual tracks without reopening the media.
class PlaybackTrackMenu extends StatelessWidget {
  final Player player;
  final bool subtitles;
  final AutomaticSubtitles? automatic;
  final AutomaticAudio? automaticAudio;
  const PlaybackTrackMenu({super.key,required this.player,required this.subtitles,this.automatic,this.automaticAudio});

  String label(String id,String? title,String? language){
    if(id=='auto')return 'Automatic';
    if(id=='no')return subtitles?'Off':'Mute audio track';
    final parts=[title,language].whereType<String>().where((s)=>s.trim().isNotEmpty).toSet();
    return parts.isEmpty?'Track $id':parts.join(' · ');
  }
  Future<void> choose(BuildContext context,String id)async{
    try{
      if(subtitles&&automatic!=null){
        await automatic!.select(id);
      }else if(subtitles){
        final tracks=player.state.tracks.subtitle;
        final matches=tracks.where((t)=>t.id==id);
        if(id=='auto'){await player.setSubtitleTrack(SubtitleTrack.auto());}
        else if(id=='no'){await player.setSubtitleTrack(SubtitleTrack.no());}
        else if(matches.isNotEmpty){await player.setSubtitleTrack(matches.first);}
      }else if(automaticAudio!=null){
        await automaticAudio!.select(id);
      }else{
        final tracks=player.state.tracks.audio;
        final matches=tracks.where((t)=>t.id==id);
        if(id=='auto'){await player.setAudioTrack(AudioTrack.auto());}
        else if(id=='no'){await player.setAudioTrack(AudioTrack.no());}
        else if(matches.isNotEmpty){await player.setAudioTrack(matches.first);}
      }
    }catch(_){
      if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not select this track.')));
    }
  }
  @override Widget build(BuildContext context)=>PopupMenuButton<String>(
    tooltip:subtitles?'Subtitles':'Audio tracks',
    icon:Icon(subtitles?Icons.closed_caption_outlined:Icons.audiotrack),
    onSelected:(id)=>unawaited(choose(context,id)),
    itemBuilder:(_){
      final selected=subtitles?(automatic?.isAutomatic==true?'auto':player.state.track.subtitle.id):player.state.track.audio.id;
      final options=<String,String>{'auto':'Automatic','no':subtitles?'Off':'Mute audio track'};
      if(subtitles){
        for(final t in player.state.tracks.subtitle){if(t.id!='auto'&&t.id!='no')options[t.id]=label(t.id,t.title,t.language);}
      }else{
        for(final t in player.state.tracks.audio){options[t.id]=label(t.id,t.title,t.language);}
      }
      return [for(final e in options.entries)CheckedPopupMenuItem<String>(
        value:e.key,checked:e.key==selected,child:Text(e.value))];
    },
  );
}

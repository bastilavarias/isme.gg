import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'automatic_subtitles.dart';

/// Expose the decoder's actual tracks without reopening the media.
class PlaybackTrackMenu extends StatelessWidget {
  final Player player;
  final bool subtitles;
  final AutomaticSubtitles? automatic;
  const PlaybackTrackMenu({super.key,required this.player,required this.subtitles,this.automatic});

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

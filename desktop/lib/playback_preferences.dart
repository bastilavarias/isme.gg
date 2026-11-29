import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract final class DesktopPlaybackPreferences {
  static const languageKey='desktop.subtitleLanguage';
  static const sizeKey='desktop.subtitleSize';
  static const awakeKey='desktop.keepAwake';
  static const sizes={'Small':22.0,'Medium':28.0,'Large':36.0,'Extra large':44.0};
  static const languages={'auto':'Automatic','eng':'English','fil':'Filipino','off':'Off'};
  static String language(SharedPreferences p){
    final value=p.getString(languageKey);
    return languages.containsKey(value)?value!:'auto';
  }
  static String size(SharedPreferences p){
    final value=p.getString(sizeKey);
    return sizes.containsKey(value)?value!:'Medium';
  }
  static bool awake(SharedPreferences p)=>p.getBool(awakeKey)??true;
  static SubtitleViewConfiguration subtitles(SharedPreferences p)=>SubtitleViewConfiguration(
    style:TextStyle(fontSize:sizes[size(p)]!,height:1.4,color:Colors.white,
      backgroundColor:const Color(0xAA000000)));
  static String normalize(String? lang){
    final value=(lang??'').trim().toLowerCase();
    if(const ['en','eng','english'].contains(value))return 'eng';
    if(const ['fil','tgl','tl','tagalog','filipino'].contains(value))return 'fil';
    return value;
  }
  static SubtitleTrack? choose(List<SubtitleTrack> tracks,String language){
    if(language=='off')return SubtitleTrack.no();
    if(language=='auto')return null;
    final usable=tracks.where((t)=>t.id!='auto'&&t.id!='no');
    return usable.where((t)=>normalize(t.language)==language).firstOrNull??
      usable.where((t)=>normalize(t.language)=='eng').firstOrNull;
  }
  static Future<void> applyLanguage(Player player,SharedPreferences prefs)async{
    final value=choose(player.state.tracks.subtitle,language(prefs));
    if(value!=null){try{await player.setSubtitleTrack(value);}catch(_){}}
  }
}

import 'automatic_subtitles.dart';
import 'package:media_kit/media_kit.dart' show SubtitleTrack;

/// Shared ordering, retry, and fallback policy. Transport and rendering are
/// injected by the platform-specific session adapter.
abstract final class SubtitlePolicy {
  static const maxCandidates=3;
  static const retryDelay=Duration(seconds:2);
  static bool preferredEmbedded(Iterable<SubtitleTrack> tracks,String language){
    if(language=='off')return false;
    final preferred=language=='auto'?'eng':AutomaticSubtitles.normalize(language);
    return tracks.any((t)=>t.id!='auto'&&t.id!='no'&&t.id.isNotEmpty&&
      AutomaticSubtitles.languageOf(t)==preferred&&
      !RegExp(r'\b(forced|commentary|signs|songs|karaoke)\b',caseSensitive:false).hasMatch(t.title??''));
  }
  static List<T> rank<T,K>(Iterable<T> rows,String language,{required String? Function(T) lang,
    required K? Function(T) key,String Function(String?) normalize=AutomaticSubtitles.normalize}){
    if(language=='off')return [];
    final preferred=language=='auto'?'eng':normalize(language);
    final items=rows.toList();
    final seen=<K>{};
    final ordered=<T>[];
    for(final group in [
      items.where((t)=>normalize(lang(t))==preferred),
      items.where((t)=>normalize(lang(t))=='eng'),
      items,
    ]){
      for(final track in group){final id=key(track);if(id!=null&&seen.add(id))ordered.add(track);}
    }
    return ordered;
  }
  static Future<List<T>> discover<T>(Future<List<T>> Function() load,
      {required bool Function() valid,Duration delay=retryDelay})async{
    for(var i=0;i<2;i++){
      if(!valid())return [];
      try{final rows=await load();if(!valid())return [];if(rows.isNotEmpty)return rows;}catch(_){}
      if(i==0&&valid())await Future<void>.delayed(delay);
    }
    return [];
  }
  static Future<bool> select<T>(Iterable<T> candidates,{required bool Function() valid,
    required Future<bool> Function(T) apply,bool Function(T)? skip})async{
    for(final track in candidates.take(maxCandidates)){
      if(!valid())return false;
      if(skip?.call(track)==true)continue;
      try{if(await apply(track)&&valid())return true;}catch(_){}
    }
    return false;
  }
}

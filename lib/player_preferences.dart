import 'package:video_player/video_player.dart';
import 'app_preferences.dart';
import 'subtitle_policy.dart';
import 'package:media_kit/media_kit.dart' show SubtitleTrack;

/// Logical-pixel sizes shared by native and overlay text captions. Preserve
/// the four user-visible choices and compensate for a scaled video surface.
double captionFontSizeFor(int size,{required bool tv,double renderScale=1}){
  final base=tv?24.0:22.0;
  final scale=renderScale.isFinite&&renderScale>0?renderScale:1.0;
  return base*[.8,1.0,1.25,1.5][size.clamp(0,3).toInt()]/scale;
}

/// A full preferred-language embedded track is stronger evidence of sync
/// than an external result matched only by title or episode.
bool preferredEmbeddedSubtitle(List<SubtitleTrack> tracks, String language) {
  return SubtitlePolicy.preferredEmbedded(tracks,language);
}

/// Match the original cinema player's language preference and explicit Off.
List<Map<String,dynamic>> subtitleCandidates(List<Map<String,dynamic>> tracks, String language) {
  return SubtitlePolicy.rank<Map<String,dynamic>,int>(tracks,language,
    lang:(t)=>t['lang']?.toString(),key:(t)=>t['id'] is int?t['id'] as int:null,
    normalize:(lang)=>AppPreferences.languageAliases[lang?.toLowerCase()]??(lang??''));
}

String audioTrackLabel(VideoAudioTrack track) {
  final channels = track.channelCount;
  final codec = track.codec?.trim();
  return [
    if (track.label?.trim().isNotEmpty == true) track.label!.trim(),
    if (track.language?.trim().isNotEmpty == true && track.language != 'und') track.language!,
    if (codec?.isNotEmpty == true) codec!,
    if (channels != null && channels > 0) channels == 2 ? 'Stereo' : channels == 1 ? 'Mono' : '$channels channels',
  ].join(' / ');
}

/// Keep the player's default selection unless there is a stereo AAC track
/// in the same language. Do not invent codecs or change dubbed language.
VideoAudioTrack? preferredAudioTrack(List<VideoAudioTrack> tracks,String preference){
  if(preference!='auto'){
    final matching=tracks.where((t)=>AppPreferences.audioLanguage(t.language)==preference).toList();
    if(matching.isNotEmpty)return compatibleAudioTrack(matching)??matching.first;
  }
  return compatibleAudioTrack(tracks);
}
VideoAudioTrack? compatibleAudioTrack(List<VideoAudioTrack> tracks) {
  final selected = tracks.where((t) => t.isSelected).firstOrNull;
  if (selected == null) return null;
  bool stereoAac(VideoAudioTrack t) {
    final codec = (t.codec ?? '').toLowerCase();
    return t.channelCount == 2 && (codec.contains('aac') || codec.contains('mp4a'));
  }
  if (stereoAac(selected)) return selected;
  final language = selected.language;
  if (language == null || language.isEmpty || language == 'und') return selected;
  return tracks.where((t) => t.language == language && stereoAac(t)).firstOrNull ?? selected;
}

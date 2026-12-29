import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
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
/// When tracks carry a filename-match score, prefer higher-scoring candidates
/// within each language bucket while preserving input order on ties.
List<Map<String,dynamic>> subtitleCandidates(List<Map<String,dynamic>> tracks, String language) {
  final indexed = <({int index, int score, Map<String, dynamic> track})>[];
  for (var i = 0; i < tracks.length; i++) {
    final score = tracks[i]['score'];
    indexed.add((index: i, score: score is num ? score.toInt() : 0, track: tracks[i]));
  }
  indexed.sort((a, b) {
    final diff = b.score.compareTo(a.score);
    return diff != 0 ? diff : a.index.compareTo(b.index);
  });
  return SubtitlePolicy.rank<Map<String,dynamic>,int>(
    indexed.map((entry) => entry.track), language,
    lang:(t)=>t['lang']?.toString(),key:(t)=>t['id'] is int?t['id'] as int:null,
    normalize:(lang)=>AppPreferences.languageAliases[lang?.toLowerCase()]??(lang??''));
}

/// Bounded per-media subtitle choice memory so backing out and resuming a
/// title restores the user's selected track and sync offset.
abstract final class SubtitleChoiceStore {
  static const storageKey = 'isme-subtitle-choices-v1';
  static const maxEntries = 30;
  static const maxOffsetMs = 30000;

  static Map<String, Map<String, dynamic>> _readAll(SharedPreferences prefs) {
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, Map<String, dynamic>>{};
      for (final entry in decoded.entries) {
        if (entry.key is String && entry.value is Map) {
          out[entry.key as String] = Map<String, dynamic>.from(entry.value as Map);
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  static Map<String, dynamic>? load(SharedPreferences prefs, String mediaId) {
    if (mediaId.isEmpty) return null;
    final row = _readAll(prefs)[mediaId];
    if (row == null) return null;
    return Map<String, dynamic>.from(row);
  }

  static int offsetMsOf(Map<String, dynamic>? saved) {
    final raw = saved?['offsetMs'];
    return raw is num ? raw.toInt().clamp(-maxOffsetMs, maxOffsetMs) : 0;
  }

  static Future<void> save(SharedPreferences prefs, String mediaId, {
    bool? embedded,
    bool off = false,
    String? name,
    String? lang,
    int? offsetMs,
  }) async {
    if (mediaId.isEmpty) return;
    final all = _readAll(prefs);
    final previous = all.remove(mediaId);
    final next = <String, dynamic>{
      if (previous != null) ...previous,
      if (off) 'off': true else 'off': false,
      if (embedded != null) 'embedded': embedded,
      if (name != null) 'name': name,
      if (lang != null) 'lang': lang,
      if (offsetMs != null) 'offsetMs': offsetMs.clamp(-maxOffsetMs, maxOffsetMs),
    };
    if (off) {
      next.remove('embedded');
      next.remove('name');
      next.remove('lang');
      next['offsetMs'] = 0;
    }
    all[mediaId] = next;
    while (all.length > maxEntries) {
      all.remove(all.keys.first);
    }
    await prefs.setString(storageKey, jsonEncode(all));
  }

  static Future<void> clear(SharedPreferences prefs, String mediaId) async {
    if (mediaId.isEmpty) return;
    final all = _readAll(prefs);
    if (all.remove(mediaId) == null) return;
    await prefs.setString(storageKey, jsonEncode(all));
  }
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

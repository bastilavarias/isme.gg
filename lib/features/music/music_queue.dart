import 'dart:convert';

final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
bool validMusicVideoId(String id) => _videoId.hasMatch(id);

String? musicVideoId(String value) {
  final raw=value.trim();
  if(validMusicVideoId(raw)) return raw;
  final uri=Uri.tryParse(raw);
  if(uri==null || uri.scheme!='https' || uri.userInfo.isNotEmpty || uri.hasPort) return null;
  String? id;
  if(uri.host=='youtu.be' && uri.pathSegments.length==1) {
    id=uri.pathSegments.single;
  } else if(const ['music.youtube.com','www.youtube.com','youtube.com','m.youtube.com'].contains(uri.host) &&
      uri.path=='/watch') {
    final values=uri.queryParametersAll['v'];
    if(values!=null && values.length==1) id=values.single;
  }
  return id!=null && validMusicVideoId(id) ? id : null;
}

class MusicTrack {
  final String id,label;
  const MusicTrack(this.id,this.label);
}

/// Immutable route arguments. A legacy one-track request still works.
class MusicQueue {
  final List<MusicTrack> tracks;
  final int selected;
  MusicQueue(List<MusicTrack> tracks,this.selected):tracks=List.unmodifiable(tracks) {
    if(tracks.isEmpty || tracks.length>50 || selected<0 || selected>=tracks.length ||
        tracks.any((t)=>!validMusicVideoId(t.id)||t.label.length>120) ||
        tracks.map((t)=>t.id).toSet().length!=tracks.length) {
      throw const FormatException('Invalid music queue');
    }
  }
  factory MusicQueue.fromMessage(String raw) {
    if(raw.length>32768) throw const FormatException('Music queue is too large');
    final decoded=jsonDecode(raw);
    if(decoded is! Map || decoded['action']!='play' || decoded['value'] is! String) {
      throw const FormatException('Invalid music request');
    }
    final id=musicVideoId(decoded['value'] as String);
    if(id==null) throw const FormatException('Invalid YouTube video ID');
    final list=decoded['queue'];
    if(list==null) return MusicQueue([MusicTrack(id,'YouTube track · $id')],0);
    if(list is! List || list.isEmpty || list.length>50) throw const FormatException('Invalid music queue');
    final tracks=<MusicTrack>[];
    for(final item in list) {
      if(item is! Map || item['id'] is! String || item['label'] is! String) {
        throw const FormatException('Invalid track');
      }
      final trackId=item['id'] as String, label=(item['label'] as String).trim();
      tracks.add(MusicTrack(trackId,label.isEmpty?'YouTube track · $trackId':label));
    }
    return MusicQueue(tracks,tracks.indexWhere((t)=>t.id==id));
  }
}

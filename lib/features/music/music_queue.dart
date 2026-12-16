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
  final String id,label,channel;
  const MusicTrack(this.id,this.label,{this.channel=''});
  String get thumbnail=>'https://i.ytimg.com/vi/$id/mqdefault.jpg';
  Map<String,String> get saved=>{'id':id,'label':label,if(channel.isNotEmpty)'channel':channel};
}

/// Immutable route arguments. A legacy one-track request still works.
class MusicQueue {
  final List<MusicTrack> tracks;
  final int selected;
  final bool autoplay;
  final String source;
  MusicQueue(List<MusicTrack> tracks,this.selected,{this.autoplay=true,this.source='Music queue'}):tracks=List.unmodifiable(tracks) {
    if(source.length>120 || tracks.isEmpty || tracks.length>50 || selected<0 || selected>=tracks.length ||
        tracks.any((t)=>!validMusicVideoId(t.id)||t.label.length>120||t.channel.length>120) ||
        tracks.map((t)=>t.id).toSet().length!=tracks.length) {
      throw const FormatException('Invalid music queue');
    }
  }
  factory MusicQueue.fromMessage(String raw) {
    if(raw.length>65536) throw const FormatException('Music queue is too large');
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
      final channel=item['channel'] is String?item['channel'] as String:'';
      tracks.add(MusicTrack(trackId,label.isEmpty?'YouTube track · $trackId':label,channel:channel));
    }
    final source=decoded['source'] is String?(decoded['source'] as String).trim():'Music queue';
    return MusicQueue(tracks,tracks.indexWhere((t)=>t.id==id),autoplay:decoded['autoplay']!=false,source:source.isEmpty?'Music queue':source);
  }
}

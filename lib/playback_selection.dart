/// Snapshot only the native engine's confirmed ready source, never a requested
/// candidate. Keep file metadata separate from measured decoder dimensions.
class ActivePlaybackSource {
  final int? index;
  final String fileName, name, advertisedQuality, transport;
  const ActivePlaybackSource({this.index,this.fileName='',this.name='',this.advertisedQuality='',this.transport='torrent'});

  static ActivePlaybackSource? fromState(Map<String,dynamic> state) {
    if(state['status']!='ready')return null;
    final index=state['selectedSource'];
    final rows=state['sources'];
    final row=rows is List&&index is int
      ?rows.whereType<Map>().where((r)=>r['index']==index).firstOrNull:null;
    String text(Object? value)=>value is String?value.trim():'';
    final t=text(state['transport']);
    return ActivePlaybackSource(index:index is int&&index>=0?index:null,
      fileName:text(state['fileName']),name:text(row?['name']),advertisedQuality:text(row?['quality']),
      transport:t=='http'?'http':'torrent');
  }

  String get label=>fileName.isNotEmpty?fileName:name.isNotEmpty?name:'File name unavailable';
  String details(num? width,num? height) {
    final resolution=playbackResolution(width,height);
    return [
      if(resolution.isNotEmpty)'Video: $resolution',
      if(advertisedQuality.isNotEmpty)'Source label: $advertisedQuality',
      label,
    ].join('\n');
  }
}

String playbackResolution(num? width,num? height) {
  if(width==null||height==null||!width.isFinite||!height.isFinite||width<=0||height<=0)return '';
  return '${width.round()} × ${height.round()}';
}

String subtitleTrackLabel(Map<String,dynamic> track) {
  String text(Object? value)=>value is String?value.trim():'';
  final language=text(track['label']).isNotEmpty?text(track['label']):text(track['lang']);
  final name=text(track['name']);
  return [if(language.isNotEmpty)language,if(name.isNotEmpty&&name!=language)name].join(' — ');
}

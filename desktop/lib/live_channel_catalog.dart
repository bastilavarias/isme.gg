import 'dart:convert';
import 'live_sources.dart';

/// An extended M3U catalog from the same trusted publisher as the schedule.
/// Channel IDs are publisher scoped; names are presentation metadata only.
/// No remote playlist crawling, URL rewriting or custom HTTP headers.
class LiveChannelCatalog {
  static final _id=RegExp(r'^[A-Za-z0-9_.-]{1,80}$');
  static final _attribute=RegExp(r'([A-Za-z0-9_-]+)="([^"]*)"');

  static Map<String,List<Map<String,dynamic>>> parse(String playlist){
    if(utf8.encode(playlist).length>192*1024)throw const FormatException('Channel catalog too large');
    final lines=const LineSplitter().convert(playlist);
    if(lines.isEmpty||lines.first.replaceFirst('\uFEFF','').trim()!='#EXTM3U'){
      throw const FormatException('Invalid M3U channel catalog');
    }
    final channels=<String,List<Map<String,dynamic>>>{};
    String? pendingId,pendingLabel,pendingBroadcaster;
    bool peer=false;
    var entries=0;
    for(final raw in lines.skip(1)){
      final line=raw.trim();
      if(line.isEmpty)continue;
      if(line.startsWith('#EXTINF:')){
        if(++entries>500)throw const FormatException('Too many channels');
        pendingId=null;pendingLabel=null;pendingBroadcaster=null;peer=false;
        // Find the first unquoted comma separating attributes from the label.
        var quoted=false,separator=-1;
        for(var i=0;i<line.length;i++){
          if(line[i]=='"')quoted=!quoted;
          if(line[i]==','&&!quoted){separator=i;break;}
        }
        if(separator<0)continue;
        final attributes=<String,String>{};
        var duplicate=false;
        for(final match in _attribute.allMatches(line.substring(0,separator))){
          final key=match.group(1)!.toLowerCase();
          if(attributes.containsKey(key))duplicate=true;
          attributes[key]=match.group(2)!;
        }
        final id=attributes['tvg-id']??'';
        final label=line.substring(separator+1).trim();
        // Publisher opt-in is mandatory; a generic M3U is not authorization.
        if(duplicate||!_id.hasMatch(id)||label.isEmpty||label.length>80||
          attributes['native-playback']!='true')continue;
        pendingId=id;pendingLabel=label;
        pendingBroadcaster=LiveFeed.validBroadcasterKey(attributes['broadcaster-key']);
        peer=attributes['peer-redistribution']=='true';
        continue;
      }
      if(line.startsWith('#')){
        // Do not interpret VLC/Kodi/HTTP options or other directives.
        if(!line.startsWith('#EXTGRP:')){pendingId=null;pendingLabel=null;}
        continue;
      }
      final id=pendingId,label=pendingLabel,broadcaster=pendingBroadcaster;
      pendingId=null;pendingLabel=null;pendingBroadcaster=null;
      if(id==null||label==null||line.length>4096)continue;
      final uri=Uri.tryParse(line);
      if(uri==null)continue;
      LiveFeed? feed;
      if(uri.scheme=='acestream'&&peer&&uri.path.isEmpty&&!uri.hasQuery&&
        !uri.hasFragment&&uri.userInfo.isEmpty&&!uri.hasPort){
        feed=LiveFeed.parseAce(label,uri.host);
      }else{
        final protocol=uri.path.toLowerCase().endsWith('.mpd')?LiveProtocol.dash:LiveProtocol.hls;
        feed=LiveFeed.parse(label,line,protocol);
      }
      if(feed==null)continue;
      final sources=channels.putIfAbsent(id,()=>[]);
      if(sources.length>=12)continue;
      final source=feed.protocol==LiveProtocol.ace
        ?<String,dynamic>{'label':feed.label,'protocol':'ace','infohash':feed.aceInfohash,'peerRedistribution':true}
        :<String,dynamic>{'label':feed.label,'protocol':feed.protocol.name,'url':feed.uri.toString()};
      if(broadcaster!=null)source['broadcasterKey']=broadcaster;
      if(!sources.any((s)=>s['protocol']==source['protocol']&&
        s['url']==source['url']&&s['infohash']==source['infohash']))sources.add(source);
    }
    return channels;
  }

  /// Transform the schedule/channel join into the existing v2 event contract.
  /// Never match by name or reuse a channel across unrelated publishers.
  static Map<String,dynamic> join(Map data){
    final playlist=data['channelCatalog'],schedule=data['broadcasts'];
    if(playlist is! String||schedule is! List||schedule.length>500){
      throw const FormatException('Invalid channel schedule');
    }
    final channels=parse(playlist);
    final broadcasts=<Map>[];
    for(final row in schedule.whereType<Map>()){
      final ids=row['channelIds'];
      if(row['nativePlayback']!=true||ids is! List||ids.isEmpty||ids.length>12||
        ids.any((id)=>id is! String||!_id.hasMatch(id)))continue;
      final sources=<Map<String,dynamic>>[];
      for(final id in ids.cast<String>().toSet()){
        for(final source in channels[id]??const <Map<String,dynamic>>[]){
          if(source['protocol']=='ace'&&row['peerRedistribution']!=true)continue;
          if(sources.length<12)sources.add(source);
        }
      }
      if(sources.isNotEmpty)broadcasts.add({...row,'sources':sources});
    }
    return {'version':2,'broadcasts':broadcasts};
  }
}

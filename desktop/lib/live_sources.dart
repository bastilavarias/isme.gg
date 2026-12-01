import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

enum LiveProtocol { hls, dash, ace }

class LiveFeed {
  const LiveFeed({required this.label,required this.uri,required this.protocol,this.broadcasterKey});
  final String? broadcasterKey;
  static String? validBroadcasterKey(Object? value)=>value is String&&RegExp(r'^thesportsdb-channel:\d{1,20}$').hasMatch(value)?value:null;
  final String label;
  final Uri uri;
  final LiveProtocol protocol;

  String? get aceInfohash=>protocol==LiveProtocol.ace&&uri.scheme=='acestream'&&
    RegExp(r'^[0-9a-f]{40}$').hasMatch(uri.host)?uri.host:null;

  /// Only called for a trusted publisher's explicit event mapping.
  static LiveFeed? parseAce(String label,String hash,{String? broadcasterKey}){
    if(label.trim().isEmpty||label.trim().length>80||
      !RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(hash))return null;
    return LiveFeed(label:label.trim(),uri:Uri(scheme:'acestream',host:hash.toLowerCase()),protocol:LiveProtocol.ace,broadcasterKey:validBroadcasterKey(broadcasterKey));
  }

  static LiveFeed? parse(String label,String raw,LiveProtocol protocol,{String? broadcasterKey}){
    if(protocol==LiveProtocol.ace)return null;
    final uri=Uri.tryParse(raw.trim());
    if(label.trim().isEmpty||label.trim().length>80||uri==null||
      uri.scheme!='https'||uri.host.isEmpty||uri.userInfo.isNotEmpty||uri.hasFragment)return null;
    final suffix=protocol==LiveProtocol.hls?'.m3u8':'.mpd';
    if(!uri.path.toLowerCase().endsWith(suffix))return null;
    return LiveFeed(label:label.trim(),uri:uri,protocol:protocol,broadcasterKey:validBroadcasterKey(broadcasterKey));
  }
}

/// Adapters return only feeds supplied for this specific event and permitted
/// for native playback. A schedule record alone is never a playable source.
abstract interface class LiveFeedProvider {
  Future<List<LiveFeed>> sources(String eventId);
}

/// Session-only: signed URLs and other private feed details are not persisted.
class LocalLiveFeedProvider implements LiveFeedProvider {
  final _feeds=<String,List<LiveFeed>>{};
  void add(String eventId,LiveFeed feed){
    if(eventId.isEmpty||eventId.length>80)throw ArgumentError('Invalid event ID');
    final list=_feeds.putIfAbsent(eventId,()=>[]);
    if(list.any((item)=>item.uri==feed.uri))return;
    if(list.length>=12)throw StateError('Source limit reached');
    list.add(feed);
  }
  bool contains(String eventId,Uri uri)=>_feeds[eventId]?.any((feed)=>feed.uri==uri)??false;
  void remove(String eventId,Uri uri){
    _feeds[eventId]?.removeWhere((item)=>item.uri==uri);
  }
  @override Future<List<LiveFeed>> sources(String eventId)async=>
    List.unmodifiable(_feeds[eventId]??const <LiveFeed>[]);
}

class LiveSourceResolver {
  LiveSourceResolver(this.providers,{http.Client? client}):_client=client??http.Client();
  final List<LiveFeedProvider> providers;
  final http.Client _client;
  Future<List<LiveFeed>> sources(String eventId)async{
    final result=<Uri,LiveFeed>{};
    for(final provider in providers){
      try{
        for(final feed in await provider.sources(eventId).timeout(const Duration(seconds:5))){
          result.putIfAbsent(feed.uri,()=>feed);
        }
      }catch(_){/* An unavailable provider must not hide other providers. */}
    }
    return result.values.toList(growable:false);
  }
  /// Metadata can rank explicitly authorized event candidates, never create them.
  static List<LiveFeed> prioritizeBroadcasters(List<LiveFeed> candidates,Iterable<String> keys){
    final known=keys.toSet();
    bool listed(LiveFeed feed)=>feed.broadcasterKey!=null&&known.contains(feed.broadcasterKey);
    return [...candidates.where(listed),...candidates.where((feed)=>!listed(feed))];
  }

  /// Probe in priority order. No redirects, credentials, source extraction,
  /// or unbounded body reads. A valid manifest is not proof of decoder success.
  Future<LiveFeed?> firstAvailable(List<LiveFeed> candidates,{bool allowMappedAce=false})async{
    // Prefer direct manifests. A publisher-mapped Ace ID is not an HTTP URL
    // and is not proven playable until the local engine creates a session.
    for(final feed in candidates.where((f)=>f.protocol!=LiveProtocol.ace).take(12)){
      try{
        if(await _probe(feed).timeout(const Duration(seconds:5)))return feed;
      }catch(_){/* Continue to next configured source. */}
    }
    if(allowMappedAce){
      for(final feed in candidates){if(feed.aceInfohash!=null)return feed;}
    }
    return null;
  }
  Future<bool> _probe(LiveFeed feed)async{
    final request=http.Request('GET',feed.uri)..followRedirects=false;
    final response=await _client.send(request);
    final iterator=StreamIterator<List<int>>(response.stream);
    try{
      if(response.statusCode!=200)return false;
      final bytes=<int>[];
      while(bytes.length<8192&&await iterator.moveNext().timeout(const Duration(seconds:3))){
        bytes.addAll(iterator.current.take(8192-bytes.length));
        if(bytes.length>=1024)break;
      }
      final prefix=utf8.decode(bytes,allowMalformed:true).trimLeft();
      return feed.protocol==LiveProtocol.hls?prefix.startsWith('#EXTM3U'):
        RegExp(r'<(?:[A-Za-z0-9_]+:)?MPD(?:\s|>)').hasMatch(prefix);
    }finally{await iterator.cancel();}
  }
  void close()=>_client.close();
}

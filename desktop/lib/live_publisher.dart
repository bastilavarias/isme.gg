import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'live_sources.dart';
import 'live_channel_catalog.dart';
import 'sports_catalog.dart';

/// Publisher-owned directory, independent of the sports metadata service.
/// IDs are scoped to a directory; a content ID is not an Ace Stream ID.
class PublishedBroadcast {
  const PublishedBroadcast({required this.contentId,required this.eventId,
    required this.expiresAt,required this.feeds,this.eventKeys=const [],this.leagueId,this.startsAt,this.endsAt});
  final String contentId,eventId;
  final List<String> eventKeys;
  final String? leagueId;
  final DateTime? startsAt,endsAt;

  bool covers(SportsEvent event,DateTime now){
    if(!expiresAt.isAfter(now)||event.statusLabel!='Live (reported)')return false;
    if(eventKeys.isEmpty)return event.broadcastKeys.contains('thesportsdb:$eventId');
    final start=event.start;
    if(start==null||leagueId!=event.league.id||startsAt==null||endsAt==null)return false;
    if(now.isBefore(startsAt!)||!now.isBefore(endsAt!))return false;
    if(start.difference(startsAt!).abs()>const Duration(minutes:30))return false;
    return eventKeys.any(event.broadcastKeys.contains);
  }
  final DateTime expiresAt;
  final List<LiveFeed> feeds;
}

class PublisherDirectory implements LiveFeedProvider {
  PublisherDirectory({http.Client? client,DateTime Function()? clock})
    :_client=client??http.Client(),_clock=clock??DateTime.now;
  final http.Client _client;
  final DateTime Function() _clock;
  List<PublishedBroadcast> _broadcasts=[];
  Uri? _endpoint;
  int _generation=0;
  Uri? get endpoint=>_endpoint;
  int get count=>_broadcasts.where((b)=>b.expiresAt.isAfter(_clock())).length;

  static Uri? parseEndpoint(String raw){
    final uri=Uri.tryParse(raw.trim());
    return uri!=null&&uri.scheme=='https'&&uri.host.isNotEmpty&&
      uri.userInfo.isEmpty&&!uri.hasFragment?uri:null;
  }

  static List<PublishedBroadcast> parse(Object? data,DateTime now){
    if(data is Map&&data['version']==3)data=LiveChannelCatalog.join(data);
    if(data is! Map||![1,2].contains(data['version'])||data['broadcasts'] is! List){
      throw const FormatException('Invalid publisher directory');
    }
    final version=data['version'];
    final rows=data['broadcasts'] as List;
    if(rows.length>500)throw const FormatException('Directory too large');
    final broadcasts=<PublishedBroadcast>[];
    final ids=<String>{};
    final idPattern=RegExp(r'^[A-Za-z0-9_-]{1,80}$');
    for(final row in rows){
      if(row is! Map)continue;
      final id=row['contentId'],event=row['eventId'],expiry=row['expiresAt'],sources=row['sources'];
      if(id is! String||!idPattern.hasMatch(id)||expiry is! String||sources is! List||
        sources.length>12||row['nativePlayback']!=true)continue;
      if(!expiry.endsWith('Z'))continue;
      final expires=DateTime.tryParse(expiry);
      if(expires==null||!expires.isAfter(now)||expires.difference(now)>const Duration(days:7))continue;
      final keys=<String>[];
      String? leagueId;
      DateTime? startsAt,endsAt;
      if(version==1){
        if(event is! String||!RegExp(r'^\d{1,20}$').hasMatch(event))continue;
      }else{
        final rawKeys=row['eventKeys'],rawLeague=row['leagueId'];
        final start=row['startsAt'],end=row['endsAt'];
        if(rawKeys is! List||rawKeys.isEmpty||rawKeys.length>8||
          rawLeague is! String||!SportLeague.values.any((l)=>l.id==rawLeague)||
          start is! String||end is! String||!start.endsWith('Z')||!end.endsWith('Z'))continue;
        final competition=SportLeague.values.singleWhere((l)=>l.id==rawLeague);
        if(rawKeys.any((k)=>k is! String||!competition.acceptsEventKey(k)))continue;
        keys.addAll(rawKeys.cast<String>().toSet());
        leagueId=rawLeague;
        startsAt=DateTime.tryParse(start);endsAt=DateTime.tryParse(end);
        if(startsAt==null||endsAt==null||!endsAt.isAfter(startsAt)||
          endsAt.difference(startsAt)>const Duration(days:2)||!endsAt.isAfter(now))continue;
      }
      final feeds=<LiveFeed>[];
      final seen=<Uri>{};
      for(final source in sources){
        if(source is! Map)continue;
        final label=source['label'],url=source['url'],protocol=source['protocol'];
        if(label is! String)continue;
        final broadcasterKey=LiveFeed.validBroadcasterKey(source['broadcasterKey']);
        if(protocol=='ace'){
          // Only v2 event-specific publisher mappings with an explicit
          // declaration permitting peer redistribution can reach Ace.
          final hash=source['infohash'];
          if(version!=2||source['peerRedistribution']!=true||hash is! String)continue;
          final feed=LiveFeed.parseAce(label,hash,broadcasterKey:broadcasterKey);
          if(feed!=null&&seen.add(feed.uri))feeds.add(feed);
          continue;
        }
        if(url is! String||url.length>4096)continue;
        final mode=protocol=='hls'?LiveProtocol.hls:protocol=='dash'?LiveProtocol.dash:null;
        if(mode==null)continue;
        final feed=LiveFeed.parse(label,url,mode,broadcasterKey:broadcasterKey);
        if(feed!=null&&seen.add(feed.uri))feeds.add(feed);
      }
      if(feeds.isEmpty||!ids.add(id))continue;
      broadcasts.add(PublishedBroadcast(contentId:id,eventId:version==1?event as String:'',
        expiresAt:expires,feeds:List.unmodifiable(feeds),eventKeys:List.unmodifiable(keys),
        leagueId:leagueId,startsAt:startsAt,endsAt:endsAt));
    }
    return List.unmodifiable(broadcasts);
  }

  Future<void> load(Uri endpoint)async{
    if(parseEndpoint(endpoint.toString())==null)throw const FormatException('Invalid directory URL');
    final generation=++_generation;
    final request=http.Request('GET',endpoint)..followRedirects=false;
    final response=await _client.send(request).timeout(const Duration(seconds:5));
    final iterator=StreamIterator<List<int>>(response.stream);
    try{
      if(response.statusCode!=200)throw StateError('Directory unavailable');
      final body=<int>[];
      final deadline=DateTime.now().add(const Duration(seconds:5));
      while(true){
        final remaining=deadline.difference(DateTime.now());
        if(remaining<=Duration.zero)throw TimeoutException('Directory response timed out');
        if(!await iterator.moveNext().timeout(remaining))break;
        if(body.length+iterator.current.length>256*1024)throw const FormatException('Directory too large');
        body.addAll(iterator.current);
      }
      final parsed=parse(jsonDecode(utf8.decode(body)),_clock());
      if(generation!=_generation)return;
      _endpoint=endpoint;
      _broadcasts=parsed;
    }finally{await iterator.cancel();}
  }

  @override Future<List<LiveFeed>> sources(String eventId)async=>[
    for(final b in _broadcasts)
      if(b.eventKeys.isEmpty&&eventId.isNotEmpty&&b.eventId==eventId&&b.expiresAt.isAfter(_clock()))...b.feeds,
  ];

  Future<List<LiveFeed>> eventSources(SportsEvent event)async=>[
    for(final b in _broadcasts)if(b.covers(event,_clock()))...b.feeds,
  ];

  Future<List<LiveFeed>> content(String contentId)async=>[
    for(final b in _broadcasts)
      if(b.contentId==contentId&&b.expiresAt.isAfter(_clock()))...b.feeds,
  ];

  void clear(){++_generation;_endpoint=null;_broadcasts=[];}
  void close(){clear();_client.close();}
}

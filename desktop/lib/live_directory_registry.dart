import 'package:shared_preferences/shared_preferences.dart';
import 'live_publisher.dart';
import 'live_sources.dart';
import 'sports_catalog.dart';

const liveDirectoryPreferenceKey='desktop.live.publisherDirectories.v1';

/// Deployment may provide a comma-separated list of trusted directory URLs.
/// No default public directory is bundled until a publisher is verified.
const _defaultDirectories=String.fromEnvironment('ISME_LIVE_DIRECTORIES');

class LiveDirectoryRegistry implements LiveFeedProvider {
  LiveDirectoryRegistry({this.prefs,PublisherDirectory Function()? factory,
    String defaults=_defaultDirectories}):_factory=factory??(()=>PublisherDirectory()){
    _endpoints=normalize(prefs?.getStringList(liveDirectoryPreferenceKey)??defaults.split(','));
    for(final endpoint in _endpoints){_directories[endpoint]=_factory();}
  }
  final SharedPreferences? prefs;
  final PublisherDirectory Function() _factory;
  final _directories=<Uri,PublisherDirectory>{};
  late List<Uri> _endpoints;
  Future<void>? _refreshing;
  bool _closed=false;
  DateTime? _lastAttempt;
  int _generation=0;
  int failures=0;

  List<Uri> get endpoints=>List.unmodifiable(_endpoints);
  int get count=>_directories.values.fold(0,(sum,d)=>sum+d.count);

  static List<Uri> normalize(Iterable<String> values){
    final result=<Uri>{};
    for(final value in values){
      if(value.length>2048)continue;
      final uri=PublisherDirectory.parseEndpoint(value);
      // Persist only public directory URLs, never signed URLs or credentials.
      if(uri!=null&&!uri.hasQuery)result.add(uri);
      if(result.length==8)break;
    }
    return result.toList(growable:false);
  }

  Future<void> configure(List<Uri> endpoints)async{
    if(_closed)return;
    final next=normalize(endpoints.map((u)=>u.toString()));
    if(prefs!=null){
      final saved=await prefs!.setStringList(liveDirectoryPreferenceKey,next.map((u)=>u.toString()).toList());
      if(!saved)throw StateError('Could not save directory settings');
    }
    if(_closed)return;
    ++_generation;
    _refreshing=null;
    _lastAttempt=null;
    for(final uri in _directories.keys.toList()){
      if(!next.contains(uri))_directories.remove(uri)?.close();
    }
    for(final uri in next){_directories.putIfAbsent(uri,_factory);}
    _endpoints=next;
    failures=0;
  }

  Future<void> refresh(){
    if(_closed||_endpoints.isEmpty)return Future.value();
    if(_refreshing!=null)return _refreshing!;
    final now=DateTime.now();
    if(_lastAttempt!=null&&now.difference(_lastAttempt!)<const Duration(seconds:15))return Future.value();
    _lastAttempt=now;
    return _refreshing=_load(_generation);
  }
  Future<void> _load(int generation)async{
    final entries=[for(final uri in _endpoints) MapEntry(uri,_directories[uri]!)];
    try{
      final result=await Future.wait(entries.map((entry)async{
        try{await entry.value.load(entry.key);return true;}catch(_){return false;}
      }));
      if(!_closed&&generation==_generation)failures=result.where((ok)=>!ok).length;
    }finally{
      if(generation==_generation)_refreshing=null;
    }
  }

  @override Future<List<LiveFeed>> sources(String eventId)async{
    final feeds=<Uri,LiveFeed>{};
    for(final directory in [for(final uri in _endpoints) _directories[uri]!]){
      for(final feed in await directory.sources(eventId)){feeds.putIfAbsent(feed.uri,()=>feed);}
    }
    return feeds.values.toList(growable:false);
  }

  /// Exact provider IDs and valid publisher coverage windows only.
  Future<List<LiveFeed>> eventSources(SportsEvent event)async{
    final feeds=<Uri,LiveFeed>{};
    for(final directory in _directories.values.toList()){
      for(final feed in await directory.eventSources(event)){
        feeds.putIfAbsent(feed.uri,()=>feed);
      }
    }
    return feeds.values.toList(growable:false);
  }

  /// A content ID may be reused by different publishers. Do not choose
  /// between unrelated broadcasts when the ID is ambiguous.
  Future<List<LiveFeed>> content(String contentId)async{
    List<LiveFeed>? match;
    for(final directory in _directories.values.toList()){
      final feeds=await directory.content(contentId);
      if(feeds.isEmpty)continue;
      if(match!=null)return [];
      match=feeds;
    }
    return match??[];
  }

  void close(){
    _closed=true;
    ++_generation;
    for(final directory in _directories.values){directory.close();}
    _directories.clear();
  }
}

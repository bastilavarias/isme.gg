import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// Optional adapter to a separately installed local Ace Stream Engine.
/// Search results are discovery metadata, not proof of redistribution rights.
class AceLiveResult {
  const AceLiveResult({required this.name,required this.infohash,required this.status,
    this.channelId,this.countries=const [],this.languages=const [],this.categories=const [],
    this.availability,this.availabilityUpdatedAt});
  final String name,infohash;
  final int status;
  final int? channelId;
  final List<String> countries,languages,categories;
  final double? availability;
  final DateTime? availabilityUpdatedAt;
  String get identityLabel=>[
    if(channelId!=null)'Channel $channelId',
    if(countries.isNotEmpty)countries.map((c)=>c.toUpperCase()).join(', '),
    if(languages.isNotEmpty)languages.join(', '),
  ].join(' · ');
  String get statusLabel=>status==2?'Listed by engine · playback unverified':'Availability unconfirmed';
}

/// The local API explicitly rejected a request. Do not expose raw engine
/// response bodies (which can contain session URLs or credentials).
class AceEngineRejected implements Exception {
  const AceEngineRejected();
}

class AceLiveClient {
  AceLiveClient({http.Client? client}):_client=client??http.Client();
  final http.Client _client;
  static final _hash=RegExp(r'^[0-9a-fA-F]{40}$');
  static bool validHash(String value)=>_hash.hasMatch(value);
  static Uri _uri(String path,[Map<String,String>? query])=>
    Uri(scheme:'http',host:'127.0.0.1',port:6878,path:path,queryParameters:query);
  static Uri? localUrl(Object? raw,String prefix){
    if(raw is! String||raw.length>4096)return null;
    final uri=Uri.tryParse(raw);
    if(uri==null||uri.scheme!='http'||!['127.0.0.1','localhost'].contains(uri.host)||
      uri.port!=6878||uri.userInfo.isNotEmpty||uri.hasFragment||
      !uri.path.startsWith(prefix)||uri.pathSegments.any((p)=>p=='..'||p=='.'))return null;
    return uri.replace(host:'127.0.0.1');
  }

  Future<Map> _json(Uri uri,{Duration timeout=const Duration(seconds:8)})async{
    final deadline=DateTime.now().add(timeout);
    final request=http.Request('GET',uri)..followRedirects=false;
    final response=await _client.send(request).timeout(timeout);
    final iterator=StreamIterator<List<int>>(response.stream);
    try{
      if(response.statusCode!=200)throw StateError('Local Ace Stream engine unavailable');
      final bytes=<int>[];
      while(true){
        final remaining=deadline.difference(DateTime.now());
        if(remaining<=Duration.zero)throw TimeoutException('Engine timeout');
        if(!await iterator.moveNext().timeout(remaining))break;
        if(bytes.length+iterator.current.length>512*1024)throw const FormatException('Engine response too large');
        bytes.addAll(iterator.current);
      }
      final value=jsonDecode(utf8.decode(bytes));
      if(value is! Map)throw const FormatException('Invalid engine response');
      if(value['error']!=null)throw const AceEngineRejected();
      return value;
    }finally{await iterator.cancel();}
  }

  static List<AceLiveResult> parseSearch(Map response){
    final result=response['result'];
    if(result is! Map||result['results'] is! List)throw const FormatException('Invalid search results');
    final found=<String,AceLiveResult>{};
    List<String> codes(Object? raw)=>raw is List?
      raw.whereType<String>().where((v)=>RegExp(r'^[A-Za-z0-9_-]{1,24}$').hasMatch(v))
        .map((v)=>v.toLowerCase()).toSet().take(20).toList(growable:false):const [];
    void add(Object? row){
      if(row is! Map)return;
      final id=row['infohash'],name=row['name'],status=row['status'];
      if(id is! String||!validHash(id)||name is! String||name.trim().isEmpty||name.length>200)return;
      final hash=id.toLowerCase();
      final channel=row['channel_id'],availability=row['availability'],updated=row['availability_updated_at'];
      found.putIfAbsent(hash,()=>AceLiveResult(name:name.trim(),infohash:hash,status:status is int?status:0,
        channelId:channel is int&&channel>0?channel:null,
        countries:codes(row['countries']),languages:codes(row['languages']),categories:codes(row['categories']),
        availability:availability is num&&availability.isFinite&&availability>=0&&availability<=1?availability.toDouble():null,
        availabilityUpdatedAt:updated is int&&updated>0&&updated<4102444800?
          DateTime.fromMillisecondsSinceEpoch(updated*1000,isUtc:true):null));
    }
    for(final group in (result['results'] as List).take(40)){
      if(group is Map&&group['items'] is List){
        for(final item in (group['items'] as List).take(40)){add(item);}
      }else{add(group);}
      if(found.length>=100)break;
    }
    return found.values.take(100).toList(growable:false);
  }

  Future<List<AceLiveResult>> search(String query)async{
    final q=query.trim();
    if(q.isEmpty||q.length>120)throw ArgumentError('Enter a search term');
    final response=await _json(_uri('/search',{'query':q,'page':'0','page_size':'30'}));
    return parseSearch(response);
  }

  Future<AceLiveSession> start(String infohash)async{
    if(!validHash(infohash))throw ArgumentError('Invalid broadcast identifier');
    final data=await _json(_uri('/ace/manifest.m3u8',{'infohash':infohash.toLowerCase(),'format':'json'}),
      timeout:const Duration(seconds:35));
    final response=data['response'];
    if(response is! Map)throw const FormatException('Invalid playback session');
    final command=localUrl(response['command_url'],'/ace/cmd/');
    final playback=localUrl(response['playback_url'],'/ace/m/');
    // Never forward a non-loopback control URL or attempt encrypted content.
    if(command==null)throw const FormatException('Invalid session control URL');
    if(playback==null||response['is_live']!=1||response['is_encrypted']!=0){
      try{await stop(command);}catch(_){}
      throw const FormatException('Unsupported broadcast session');
    }
    return AceLiveSession(playback:playback,command:command);
  }

  Future<void> stop(Uri command)async{
    final validated=localUrl(command.toString(),'/ace/cmd/');
    if(validated==null)return;
    await _json(validated.replace(queryParameters:{...validated.queryParameters,'method':'stop'}));
  }
  void close()=>_client.close();
}

class AceLiveSession {
  const AceLiveSession({required this.playback,required this.command});
  final Uri playback,command;
}

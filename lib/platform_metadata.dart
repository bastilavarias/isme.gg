import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'engine.dart';
import 'metadata_catalog_client.dart';
import 'platform_rail.dart';

/// Shared metadata-only transport, with bounded local cache and no TMDB key.
class PlatformMetadata {
  final SharedPreferences prefs;
  final Uri? endpoint;
  final http.Client _client;
  final _pending=<String,Future<Map<String,dynamic>>>{};
  final _directories=<String,List<WatchProvider>>{};
  final _badgeMemo=<String,Future<List<PlatformBrand>>>{};
  final _badgeLanes=<Future<void>>[Future.value(),Future.value()];
  int _lane=0;
  bool _closed=false;
  PlatformMetadata(this.prefs,{String baseUrl=MetadataCatalogClient.configuredUrl,http.Client? client}):
    endpoint=_endpoint(baseUrl),_client=client??http.Client();
  static Uri? _endpoint(String url){
    final uri=Uri.tryParse(url.trim());
    return uri!=null&&uri.scheme=='https'&&uri.host.isNotEmpty&&uri.userInfo.isEmpty&&!uri.hasQuery&&!uri.hasFragment&&
      (uri.path.isEmpty||uri.path=='/')?uri:null;
  }
  bool get configured=>endpoint!=null;
  static const _prefix='isme-platform-metadata-v1:';
  String _key(String path,Map<String,String> query){
    final uri=endpoint!.replace(path:path,queryParameters:query);
    return '$_prefix${sha256.convert(utf8.encode(uri.toString()))}';
  }
  Map<String,dynamic>? _cached(String key,{required bool fresh}){
    try{
      final row=jsonDecode(prefs.getString(key)??'null');
      if(row is! Map||row['saved'] is! int||row['data'] is! Map<String,dynamic>)return null;
      final age=DateTime.now().millisecondsSinceEpoch-(row['saved'] as int);
      if(age<0||age>Duration(hours:fresh?6:36).inMilliseconds)return null;
      return row['data'] as Map<String,dynamic>;
    }catch(_){return null;}
  }
  Future<Map<String,dynamic>?> _get(String path,Map<String,String> query,String mode)async{
    if(!configured||_closed)throw StateError('Platform metadata unavailable');
    final key=_key(path,query),cached=_cached(key,fresh:false);
    if(mode=='cached')return cached;
    if(mode!='refresh'&&_cached(key,fresh:true)!=null)return cached;
    final existing=_pending[key];
    if(existing!=null)return existing;
    final job=()async{
      try{
        final request=http.Request('GET',endpoint!.replace(path:path,queryParameters:query))..followRedirects=false;
        request.headers['Accept']='application/json';
        final response=await _client.send(request).timeout(const Duration(seconds:20));
        if(response.statusCode!=200||!(response.headers['content-type']??'').contains('application/json')||
            (response.contentLength??0)>MetadataCatalogClient.maxBytes){
          await response.stream.listen((_){}).cancel();throw const FormatException('Platform metadata unavailable');
        }
        final bytes=await response.stream.timeout(const Duration(seconds:5)).fold<List<int>>([], (all,chunk){
          if(all.length+chunk.length>MetadataCatalogClient.maxBytes)throw const FormatException('Platform response too large');
          return all..addAll(chunk);
        }).timeout(const Duration(seconds:20));
        final envelope=jsonDecode(utf8.decode(bytes));
        if(envelope is! Map||envelope['schema']!=1||envelope['mode']!='live'||envelope['data'] is! Map<String,dynamic>){
          throw const FormatException('Invalid platform metadata');
        }
        final data=envelope['data'] as Map<String,dynamic>;
        _validate(data,query,path);
        if(!_closed&&response.headers['x-metadata-cache']!='STALE'){
          try{
            final keys=prefs.getKeys().where((k)=>k.startsWith(_prefix)).toList();
            if(keys.length>=120&&!keys.contains(key))for(final k in keys.take(16)){await prefs.remove(k);}
            await prefs.setString(key,jsonEncode({'saved':DateTime.now().millisecondsSinceEpoch,'data':data}));
          }catch(_){}
        }
        return data;
      }catch(_){if(cached!=null){_validate(cached,query,path);return cached;}rethrow;}
    }();
    _pending[key]=job;
    try{return await job;}finally{if(identical(_pending[key],job))_pending.remove(key);}
  }
  static void _validate(Map<String,dynamic> data,Map<String,String> query,String path){
    if(data['region']!=query['region'])throw const FormatException('Platform region mismatch');
    if(path=='/v1/platforms'){_providers(data);return;}
    if(data['kind']!=query['kind'])throw const FormatException('Platform type mismatch');
    if(path=='/v1/platform/availability'){
      if(data['id']!=int.tryParse(query['id']??'')||data['brands'] is! List||
          (data['brands'] as List).any((b)=>!const {'iwant','viu'}.contains(b)&&!PlatformBrand.brands.skip(1).any((brand)=>brand.key==b))){
        throw const FormatException('Availability identity mismatch');
      }
      return;
    }
    if(data['platform']!=query['platform']||data['row']!=query['row'])throw const FormatException('Platform catalog mismatch');
    _movies(data,query['kind']!);
  }
  static List<WatchProvider> _providers(Map<String,dynamic> data){
    final rows=data['providers'];
    if(rows is! List||rows.length>150)throw const FormatException('Invalid provider directory');
    final seen=<int>{};
    return [for(final r in rows)
      if(r is Map&&r['id'] is int&&(r['id'] as int)>0&&r['name'] is String&&seen.add(r['id'] as int))
        WatchProvider(id:r['id'] as int,name:r['name'] as String,logo:_image(r['logo'],size:'w185'),
          movie:data['region']!='GLOBAL'&&r['movie']==true,tv:data['region']!='GLOBAL'&&r['tv']==true)];
  }
  static String _image(Object? path,{String size='w342'})=>path is String&&RegExp(r'^/[A-Za-z0-9_-]+\.(jpg|jpeg|png|webp)$').hasMatch(path)?
    'https://image.tmdb.org/t/p/$size$path':'';
  static List<Movie> _movies(Map<String,dynamic> data,String kind){
    final rows=data['items'];
    if(rows is! List||rows.length>20)throw const FormatException('Invalid platform titles');
    final seen=<int>{},movies=<Movie>[];
    for(final r in rows){
      if(r is! Map||r['media_type']!=kind||r['id'] is! int||(r['id'] as int)<1||(r['id'] as int)>999999999)throw const FormatException('Invalid platform title identity');
      final id=r['id'] as int,title=r[kind=='tv'?'name':'title'];
      if(title is! String||title.trim().isEmpty||!seen.add(id))continue;
      final date=r[kind=='tv'?'first_air_date':'release_date'] is String?r[kind=='tv'?'first_air_date':'release_date'] as String:'';
      final animated=r['genre_ids'] is List&&(r['genre_ids'] as List).contains(16);
      final japanese=r['original_language']=='ja'||(r['origin_country'] is List&&(r['origin_country'] as List).contains('JP'));
      movies.add(Movie(id:'tmdb:$kind:$id',tmdbId:id,title:title,type:kind=='tv'?(animated&&japanese?'Anime':'Series'):'Movie',
        animeFilm:kind=='movie'&&animated&&japanese,description:r['overview'] is String?r['overview'] as String:'',
        poster:_image(r['poster_path']),backdrop:_image(r['backdrop_path'],size:'w780'),
        releaseDate:date,year:date.length>=4?date.substring(0,4):''));
    }
    return movies;
  }
  Future<List<WatchProvider>> directory(String region,{String mode='normal'})async{
    final data=await _get('/v1/platforms',{'region':region},mode);
    if(data==null)return [];
    _validate(data,{'region':region},'/v1/platforms');
    final rows=_providers(data);_directories[region]=rows;return rows;
  }
  PlatformBrand? brandForIds(String region,List<int> ids,String kind){
    final rows=_directories[region]??[];
    return PlatformBrand.brands.skip(1).where((brand){
      final valid=brand.matches(rows).where((p)=>kind=='tv'?p.tv:p.movie).map((p)=>p.id).toSet();
      return ids.isNotEmpty&&ids.every(valid.contains);
    }).firstOrNull;
  }
  Future<CatalogSnapshot> catalog(String region,PlatformBrand brand,String kind,String row,{String mode='normal'})async{
    final query={'region':region,'platform':brand.key,'kind':kind,'row':row};
    final data=await _get('/v1/catalog/platform',query,mode);
    if(data==null)return const CatalogSnapshot([],cacheHit:false,stale:true);
    _validate(data,query,'/v1/catalog/platform');
    return CatalogSnapshot(_movies(data,kind),cacheHit:mode=='cached',stale:mode=='cached'&&_cached(_key('/v1/catalog/platform',query),fresh:true)==null,source:'central_platform');
  }
  Future<List<PlatformBrand>> brandsFor(Movie movie,String region){
    if(!configured||_closed||movie.tmdbId<=0)return Future.value([]);
    final kind=movie.episodic?'tv':'movie',key='$region:$kind:${movie.tmdbId}';
    if(_badgeMemo.containsKey(key))return _badgeMemo[key]!;
    // No unbounded cold-start badge queue. Only a small number of visible
    // cards can request uncached availability in each session.
    final query={'region':region,'kind':kind,'id':'${movie.tmdbId}'};
    final cached=_cached(_key('/v1/platform/availability',query),fresh:true);
    if(cached==null&&_badgeMemo.length>=32)return Future.value([]);
    final lane=_lane++%_badgeLanes.length;
    final job=_badgeLanes[lane].then<List<PlatformBrand>>((_)async{
      if(_closed)return [];
      try{
        final data=await _get('/v1/platform/availability',query,'normal');
        if(data==null)return [];
        _validate(data,query,'/v1/platform/availability');
        return PlatformBrand.brands.skip(1).where((b)=>(data['brands'] as List).contains(b.key)).toList();
      }catch(_){return [];}
    });
    _badgeLanes[lane]=job.then<void>((_){});
    if(_badgeMemo.length<120)_badgeMemo[key]=job;
    return job;
  }
  void close(){_closed=true;_client.close();_pending.clear();_badgeMemo.clear();}
}

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:ismegg/engine.dart';
import 'package:ismegg/platform_metadata.dart';
import 'package:ismegg/platform_rail.dart' show PlatformBrand;
import 'package:shared_preferences/shared_preferences.dart';
import 'library_store.dart';

/// Metadata only. Does not resolve media streams or participate in playback.
class DesktopMetadata {
  DesktopMetadata(this.prefs,{http.Client? client,String? credential,DesktopLibrary? store,this.searchOnly=false}):
    _store=store??DesktopLibrary.legacy(prefs),_client=client??http.Client(),_credential=(credential??const String.fromEnvironment('ISME_TMDB_CLIENT_CREDENTIAL')).trim();
  final SharedPreferences prefs;
  late final PlatformMetadata central=PlatformMetadata(prefs);
  bool get platformsConfigured=>central.configured||configured;
  // Production Home uses only cached legacy metadata. Explicit Search is the
  // sole catalog operation allowed to use a direct client credential.
  final bool searchOnly;
  final DesktopLibrary _store;
  final http.Client _client;
  final String _credential;
  static const prefix='desktop.metadata.v1.';
  static const regions={'PH':'Philippines','US':'United States','GB':'United Kingdom',
    'KR':'South Korea','JP':'Japan','SG':'Singapore','AU':'Australia','CA':'Canada'};
  String get region=>regions.containsKey(prefs.getString('desktop.region'))?prefs.getString('desktop.region')!:'PH';
  bool get configured=>_credential.isNotEmpty;
  bool _closed=false;
  DateTime? _blockedUntil;
  int _cacheEpoch=0;
  final _pending=<String,Future<Map<String,dynamic>>>{};
  final _lanes=List<Future<void>>.generate(3,(_)=>Future.value());
  int _lane=0;
  static bool _apiKey(String value)=>RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(value);
  static String artwork(Object? path,{String size='w500'}){
    final p=path?.toString()??'';
    return RegExp(r'^/[A-Za-z0-9_.-]+$').hasMatch(p)?'https://image.tmdb.org/t/p/$size$p':'';
  }

  Future<Map<String,dynamic>> get(String path,Map<String,String> query,{Duration ttl=const Duration(hours:12),bool searchRequest=false}) {
    if(_closed||!configured)return Future.error(StateError('Regional metadata unavailable'));
    final sorted=query.keys.toList()..sort();
    final cacheKey=prefix+Uri(path:path,queryParameters:{for(final k in sorted)k:query[k]!}).toString();
    final pending=_pending[cacheKey];
    if(pending!=null)return pending;
    Map<String,dynamic>? cached;
    try{
      final row=jsonDecode(_store.getString(cacheKey)??'null');
      if(row is Map<String,dynamic> && row['data'] is Map<String,dynamic>){
        final time=DateTime.fromMillisecondsSinceEpoch((row['at'] as num).toInt());
        final age=DateTime.now().difference(time);
        if(age<ttl+const Duration(days:1))cached=row['data'] as Map<String,dynamic>;
        if(age<ttl&&cached!=null)return Future.value(cached);
      }
    }catch(_){}
    final permittedSearch=searchRequest&&(
      (path=='search/multi'&&(query['query']??'').trim().isNotEmpty)||
      RegExp(r'^(movie|tv)/[1-9][0-9]*/external_ids$').hasMatch(path));
    if(searchOnly&&!permittedSearch)return Future.value(cached??<String,dynamic>{});
    final lane=_lane++%_lanes.length,epoch=_cacheEpoch;
    final request=_lanes[lane].then((_)async{
      if(_closed)throw StateError('Metadata closed');
      try{
        if(_blockedUntil?.isAfter(DateTime.now())??false)throw StateError('Metadata temporarily unavailable');
        final uri=Uri.https('api.themoviedb.org','/3/$path',{
          ...query,if(_apiKey(_credential))'api_key':_credential,
        });
        final response=await _client.get(uri,headers:{
          'Accept':'application/json',if(!_apiKey(_credential))'Authorization':'Bearer $_credential',
        }).timeout(const Duration(seconds:12));
        if([401,403,429].contains(response.statusCode)){
          _blockedUntil=DateTime.now().add(Duration(minutes:response.statusCode==429?2:10));
        }
        if(response.statusCode!=200||response.bodyBytes.length>2*1024*1024)
          throw StateError('Metadata unavailable (HTTP ${response.statusCode})');
        final value=jsonDecode(utf8.decode(response.bodyBytes));
        if(value is! Map<String,dynamic>)throw StateError('Invalid metadata response');
        if(!_closed&&epoch==_cacheEpoch&&path!='search/multi'){
          // Bound the persisted response cache; never persist credentials.
          final keys=_store.getKeys().where((k)=>k.startsWith(prefix)).toList();
          await _store.apply({
            if(keys.length>=240&&!keys.contains(cacheKey))for(final k in keys.take(20))k:null,
            cacheKey:jsonEncode({'at':DateTime.now().millisecondsSinceEpoch,'data':value}),
          });
        }
        return value;
      }catch(_){
        if(cached!=null)return cached;
        throw StateError('Metadata temporarily unavailable. Please retry.');
      }
    });
    _lanes[lane]=request.then<void>((_){},onError:(Object _,StackTrace __){});
    _pending[cacheKey]=request;
    void forget(){if(identical(_pending[cacheKey],request))_pending.remove(cacheKey);}
    unawaited(request.then<void>((_)=>forget(),onError:(Object _,StackTrace __)=>forget()));
    return request;
  }

  static Iterable<Map<String,dynamic>> rows(Object? value)=>value is List?value.whereType<Map<String,dynamic>>():const [];
  Future<List<WatchProvider>> platforms(String country)async{
    if(central.configured)return central.directory(country);
    final results=await Future.wait([for(final kind in ['movie','tv'])
      get('watch/providers/$kind',{'watch_region':country})]);
    final providers=<int,WatchProvider>{};
    for(var i=0;i<results.length;i++){
      for(final row in rows(results[i]['results'])){
        final id=row['provider_id'];
        if(id is! int||id<=0)continue;
        final previous=providers[id];
        providers[id]=WatchProvider(id:id,name:row['provider_name']?.toString()??'',
          logo:artwork(row['logo_path'],size:'w92'),
          movie:i==0||previous?.movie==true,tv:i==1||previous?.tv==true);
      }
    }
    return providers.values.toList();
  }
  Future<int?> tmdbId(Movie movie)async{
    if(movie.tmdbId>0)return movie.tmdbId;
    if(!RegExp(r'^imdb:tt[0-9]{7,10}$').hasMatch(movie.id))return null;
    final found=await get('find/${movie.id.substring(5)}',{'external_source':'imdb_id'},ttl:const Duration(days:7));
    final matches=rows(found[movie.episodic?'tv_results':'movie_results']);
    if(matches.length!=1)return null;
    final id=matches.first['id'];
    return id is int&&id>0?id:null;
  }
  Future<List<PlatformBrand>> brandsFor(Movie movie,String country)async{
    if(_closed)return [];
    if(central.configured)return central.brandsFor(movie,country);
    if(!configured)return [];
    try{
      final id=await tmdbId(movie);
      if(id==null)return [];
      final data=await get('${movie.episodic?'tv':'movie'}/$id/watch/providers',{});
      final results=data['results'];
      final regional=results is Map?results[country]:null;
      if(regional is! Map)return [];
      final names=rows(regional['flatrate']).map((r)=>r['provider_name']?.toString().trim().toLowerCase()).toSet();
      return PlatformBrand.brands.skip(1).where((b)=>b.aliases.any(names.contains)).toList();
    }catch(_){return [];}
  }
  /// Resolve metadata to canonical IMDb identities. Unknown matches are omitted
  /// rather than inventing an identity or changing existing library keys.
  Future<List<Movie>> titles(String kind,List<Map<String,dynamic>> input,{bool searchRequest=false})async{
    final result=await Future.wait(input.take(24).map((row)async{
      final id=row['id'];
      if(id is! int||id<=0||row['adult']==true)return null;
      try{
        final external=await get('$kind/$id/external_ids',{},ttl:const Duration(days:7),searchRequest:searchRequest);
        if(external.containsKey('id')&&external['id']!=id)return null;
        final imdb=external['imdb_id']?.toString()??'';
        if(!RegExp(r'^tt[0-9]{7,10}$').hasMatch(imdb))return null;
        final title=(row[kind=='tv'?'name':'title']??'').toString().trim();
        if(title.isEmpty)return null;
        final date=(row[kind=='tv'?'first_air_date':'release_date']??'').toString();
        final genreIds=row['genre_ids'] is List?row['genre_ids'] as List:const [];
        return Movie(id:'imdb:$imdb',tmdbId:id,title:title,type:kind=='tv'?(isJapaneseAnimation(row)?'Anime':'Series'):'Movie',
          animeFilm:kind=='movie'&&isJapaneseAnimation(row),
          year:date.length>=4?date.substring(0,4):'',releaseDate:date,description:(row['overview']??'').toString(),
          poster:artwork(row['poster_path']),backdrop:artwork(row['backdrop_path'],size:'w1280'),
          genre:genreIds.map((g)=>genreNames[g]).whereType<String>().join(', '));
      }catch(_){return null;}
    }));
    final seen=<String>{};
    return result.whereType<Movie>().where((m)=>seen.add(m.id)).toList();
  }
  static const genreNames={28:'Action',12:'Adventure',16:'Animation',35:'Comedy',80:'Crime',
    99:'Documentary',18:'Drama',10751:'Family',14:'Fantasy',36:'History',27:'Horror',
    10402:'Music',9648:'Mystery',10749:'Romance',878:'Science Fiction',53:'Thriller',
    10752:'War',37:'Western',10759:'Action & Adventure',10762:'Kids',10763:'News',
    10764:'Reality',10765:'Sci-Fi & Fantasy',10766:'Soap',10767:'Talk',10768:'War & Politics'};
  Future<List<Movie>> searchTitles(String query)async{
    final term=query.trim();
    if(!configured||term.isEmpty||term.length>120)return [];
    final data=await get('search/multi',{'query':term,'include_adult':'false','language':'en-US'},searchRequest:true);
    final candidates=rows(data['results']).where((row)=>row['adult']!=true&&
      const ['movie','tv'].contains(row['media_type'])).take(10).toList();
    final result=await Future.wait([
      for(final kind in ['movie','tv'])titles(kind,candidates.where((row)=>row['media_type']==kind).toList(),searchRequest:true),
    ]);
    return result.expand((batch)=>batch).toList();
  }
  Future<List<Movie>> discover(String kind,Map<String,String> query)async{
    final data=await get('discover/$kind',{'sort_by':'popularity.desc','include_adult':'false',...query});
    return titles(kind,rows(data['results']).toList());
  }
  Future<List<Movie>> weekly(String kind,{bool animeOnly=false})async{
    final data=await get('trending/$kind/week',{},ttl:const Duration(hours:3));
    var candidates=rows(data['results']);
    if(animeOnly)candidates=candidates.where(isJapaneseAnimation);
    final first=await titles(kind,candidates.toList());
    if(!animeOnly||first.length>=10)return first.take(10).toList();
    // Match Android: at most two weekly pages, never fill with unrelated popularity.
    try{
      final next=await get('trending/$kind/week',{'page':'2'},ttl:const Duration(hours:3));
      final second=await titles(kind,rows(next['results']).where(isJapaneseAnimation).toList());
      final seen=<String>{};
      return [...first,...second].where((m)=>seen.add(m.id)).take(10).toList();
    }catch(_){if(first.isEmpty)rethrow;return first;}
  }
  static bool isJapaneseAnimation(Map<String,dynamic> row){
    final genres=row['genre_ids'],countries=row['origin_country'];
    return genres is List&&genres.contains(16)&&
      countries is List&&countries.contains('JP');
  }
  Future<List<Movie>> platformCatalog(PlatformBrand brand,String kind,String country,
      List<WatchProvider> providers)async{
    if(central.configured)return (await central.catalog(country,brand,kind,'popular')).movies;
    final ids=brand.matches(providers).where((p)=>kind=='tv'?p.tv:p.movie).map((p)=>p.id).toSet();
    if(ids.isEmpty)return [];
    return discover(kind,{'watch_region':country,'with_watch_providers':ids.join('|'),
      'with_watch_monetization_types':'flatrate'});
  }
  Future<void> clearCache()async{
    _cacheEpoch++;
    _pending.clear();
    await _store.apply({for(final key in _store.getKeys().where((k)=>k.startsWith(prefix)))key:null});
  }
  void close(){_closed=true;central.close();_client.close();}
}

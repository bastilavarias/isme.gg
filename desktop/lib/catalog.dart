import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:ismegg/engine.dart';
import 'package:ismegg/media_identity.dart';
import 'episode_model.dart';
import 'library_store.dart';

enum DesktopPage { home, movies, series, anime, korean, pinoy, search, saved }

extension DesktopPageLabel on DesktopPage {
  String get label=>switch(this){
    DesktopPage.home=>'Home',DesktopPage.movies=>'Movies',DesktopPage.series=>'TV Series',
    DesktopPage.anime=>'Anime',DesktopPage.korean=>'K-Drama',DesktopPage.pinoy=>'Pinoy',
    DesktopPage.search=>'Search',DesktopPage.saved=>'My List',
  };
  bool get collection=>this==DesktopPage.anime||this==DesktopPage.korean||this==DesktopPage.pinoy;
}

/// Desktop metadata adapter. Deliberately separate from Android MethodChannels.
/// It never resolves media sources or claims a title is available to play.
abstract interface class DesktopCatalog {
  Future<List<Movie>> browse(DesktopPage page,{String query=''});
  void close();
}
class CinemetaDesktopCatalog implements DesktopCatalog {
  CinemetaDesktopCatalog({http.Client? client,this.library}):_client=client??http.Client();
  final DesktopLibrary? library;
  final http.Client _client;
  static const host='v3-cinemeta.strem.io';
  final _logos=<String,String>{};
  String logoFor(Movie movie)=>_logos[movie.id]??'';
  static String logoFromMeta(Map row){
    final id=row['id']?.toString()??'';
    final url=Uri.tryParse(row['logo']?.toString()??'');
    return RegExp(r'^tt[0-9]{7,10}$').hasMatch(id)&&url!=null&&url.scheme=='https'&&url.host.isNotEmpty
      ?url.toString():'';
  }
  @override Future<List<Movie>> browse(DesktopPage page,{String query=''}) async {
    if(page==DesktopPage.anime)return _animeFallback();
    if(page==DesktopPage.saved||page==DesktopPage.korean||page==DesktopPage.pinoy)return [];
    final q=query.trim();
    // Empty Search shows the actual top catalog, so filters remain useful.
    final types=page==DesktopPage.series?['series']:(page==DesktopPage.search||page==DesktopPage.home)?['movie','series']:['movie'];
    final batches=await Future.wait(types.map((type)=>_fetch(type,q)));
    final seen=<String>{};
    return batches.expand((x)=>x).where((m)=>seen.add(m.id)).toList();
  }
  // Known Japanese anime titles (films and series), fetched from Cinemeta
  // without a TMDB credential. Do not label all Western animation as anime.
  static const animeSeeds=<String,List<String>>{
    'series':['tt2560140','tt0877057','tt0988824','tt0409591','tt9335498','tt0388629'],
    'movie':['tt0245429','tt5311514','tt0119698','tt0096283','tt0347149','tt0097814'],
  };
  Future<List<Movie>> _animeFallback()async{
    final results=await Future.wait([
      for(final entry in animeSeeds.entries)for(final id in entry.value)
        _animeMeta(entry.key,id),
    ]);
    return results.whereType<Movie>().toList();
  }
  Future<Movie?> _animeMeta(String kind,String id)async{
    final key='desktop.metadata.v1.anime:$id';
    try{
      Map? row;
      final cached=jsonDecode(library?.getString(key)??'null');
      if(cached is Map&&cached['row'] is Map&&cached['at'] is int&&
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(cached['at'] as int))<const Duration(days:2)){
        row=cached['row'] as Map;
      }
      if(row==null){
        final response=await _client.get(Uri.https(host,'/meta/$kind/$id.json')).timeout(const Duration(seconds:12));
        if(response.statusCode!=200||response.bodyBytes.length>1024*1024)return null;
        final data=jsonDecode(response.body);
        if(data is! Map||data['meta'] is! Map)return null;
        row=data['meta'] as Map;
        if(row['id']!=id||row['type']!=kind)return null;
        await library?.apply({key:jsonEncode({'at':DateTime.now().millisecondsSinceEpoch,'row':row})});
      }
      if(row['id']!=id||row['type']!=kind)return null;
      final movie=_parseRows([row],kind).firstOrNull;
      return movie==null?null:Movie.fromJson({...movie.toJson(),
        'type':kind=='series'?'Anime':'Movie','animeFilm':kind=='movie'});
    }catch(_){return null;}
  }
  Future<List<Movie>> _fetch(String type,String query)async{
    final key='desktop.metadata.v1.cinemeta:$type:${Uri.encodeComponent(query)}';
    List? cached;
    try{
      final entry=jsonDecode(library?.getString(key)??'null');
      if(entry is Map&&entry['rows'] is List&&entry['at'] is int){
        final age=DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(entry['at'] as int));
        if(age<const Duration(days:2))cached=entry['rows'] as List;
        if(cached!=null&&age<const Duration(minutes:15))return _parseRows(cached,type);
      }
    }catch(_){}
    try{
      final rows=await _fetchRows(type,query);
      if(library!=null){
        try{
          final keys=library!.getKeys().where((k)=>k.startsWith('desktop.metadata.v1.cinemeta:')).toList();
          await library!.apply({
            if(keys.length>=32&&!keys.contains(key))for(final k in keys.take(8))k:null,
            key:jsonEncode({'at':DateTime.now().millisecondsSinceEpoch,'rows':rows}),
          });
        }catch(_){}
      }
      return _parseRows(rows,type);
    }catch(_){if(cached!=null)return _parseRows(cached,type);rethrow;}
  }
  Future<List> _fetchRows(String type,String query)async{
    final suffix=query.isEmpty?'':'/search=${Uri.encodeComponent(query)}';
    final url=Uri.parse('https://$host/catalog/$type/top$suffix.json');
    final request=await _client.send(http.Request('GET',url)..headers['Accept']='application/json')
      .timeout(const Duration(seconds:15));
    final buffer=<int>[];
    await for(final chunk in request.stream.timeout(const Duration(seconds:15))){
      if(buffer.length+chunk.length>1024*1024)throw const FormatException('Catalog response too large');
      buffer.addAll(chunk);
    }
    if(request.statusCode!=200)throw StateError('Catalog unavailable (HTTP ${request.statusCode})');
    final data=jsonDecode(utf8.decode(buffer));
    if(data is! Map||data['metas'] is! List)throw const FormatException('Invalid catalog response');
    return data['metas'] as List;
  }
  List<Movie> _parseRows(List rows,String type){
    for(final row in rows.whereType<Map>()){
      if(row['type']!=type)continue;
      final logo=MediaIdentity.artwork('imdb:${row['id']}',logoFromMeta(row));
      if(logo.isNotEmpty){
        _logos['imdb:${row['id']}']=logo;
        if(_logos.length>500)_logos.remove(_logos.keys.first);
      }
    }
    return parseMetas(rows,type);
  }
  // Cinemeta's small poster is 300×450; its verified medium variant is 500×750.
  static String desktopPosterUrl(String value){
    final uri=Uri.tryParse(value);
    if(uri!=null&&uri.scheme=='https'&&uri.host=='images.metahub.space'&&
      RegExp(r'^/poster/small/tt[0-9]{7,10}/img$').hasMatch(uri.path)){
      return uri.replace(path:uri.path.replaceFirst('/small/','/medium/')).toString();
    }
    return value;
  }
  static List<Movie> parseMetas(List rows,String type){
    String field(Object? value)=>value?.toString().trim()??'';
    String image(Object? value){
      final url=Uri.tryParse(field(value));
      return url!=null&&url.scheme=='https'&&url.host.isNotEmpty?url.toString():'';
    }
    final movies=<Movie>[];
    for(final row in rows){
      if(row is! Map||row['type']!=type)continue;
      final id=field(row['id']), title=field(row['name']);
      if(!RegExp(r'^tt[0-9]{7,10}$').hasMatch(id)||title.isEmpty)continue;
      movies.add(Movie.fromJson({
        'id':'imdb:$id','title':title,'type':type=='series'?'Series':'Movie',
        'poster':desktopPosterUrl(image(row['poster'])),'backdrop':image(row['background']),
        'description':field(row['description']),'year':field(row['releaseInfo']??row['year']),
        'releaseDate':field(row['released']),'runtime':field(row['runtime']),
        'genre':(row['genres']??row['genre']) is List
          ?((row['genres']??row['genre']) as List).map(field).where((g)=>g.isNotEmpty).join(', ')
          :field(row['genres']??row['genre']),'rating':field(row['imdbRating']),
      }));
      if(movies.length==50)break;
    }
    return movies;
  }
  final _movieRuntimes=<String,String>{};
  Future<Movie> withMovieRuntime(Movie movie)async{
    if(movie.episodic||MediaIdentity.catalogRuntime(movie.runtime)!=null)return movie;
    final imdb=MediaIdentity.imdb(movie.id);
    if(imdb==null)return movie;
    final key='${movie.id}:${movie.year}';
    final cached=_movieRuntimes[key];
    if(cached!=null)return Movie.fromJson({...movie.toJson(),'runtime':cached});
    final response=await _client.get(Uri.https(host,'/meta/movie/$imdb.json')).timeout(const Duration(seconds:5));
    if(response.statusCode!=200||response.bodyBytes.length>1024*1024)return movie;
    final data=jsonDecode(response.body);
    final meta=data is Map?data['meta']:null;
    if(meta is! Map||meta['id']!=imdb||meta['type']!='movie'||
        !MediaIdentity.compatibleYears(movie.year,(meta['releaseInfo']??meta['year']??'').toString())){
      throw const FormatException('Movie metadata identity mismatch');
    }
    final runtime=meta['runtime']?.toString()??'';
    if(MediaIdentity.catalogRuntime(runtime)==null)return movie;
    if(_movieRuntimes.length>=150)_movieRuntimes.remove(_movieRuntimes.keys.first);
    _movieRuntimes[key]=runtime;
    return Movie.fromJson({...movie.toJson(),'runtime':runtime});
  }

  Future<List<DesktopEpisode>> episodes(Movie movie)async{
    if(!RegExp(r'^imdb:tt[0-9]{7,10}$').hasMatch(movie.id))return [];
    final id=movie.id.substring(5);
    final response=await _client.get(Uri.https(host,'/meta/series/$id.json')).timeout(const Duration(seconds:15));
    if(response.statusCode!=200||response.bodyBytes.length>4*1024*1024)throw StateError('Episode list unavailable');
    final data=jsonDecode(response.body);
    final meta=data is Map?data['meta']:null;
    if(meta is! Map||meta['id']!=id||meta['type']!='series'){
      throw const FormatException('Episode metadata identity mismatch');
    }
    final rows=meta['videos'];
    if(rows is! List)return [];
    final result=<DesktopEpisode>[];
    for(final row in rows){
      if(row is! Map)continue;
      final season=row['season'],number=row['episode'];
      if(season is! int||number is! int||season<0||number<1)continue;
      final expected='$id:$season:$number';
      if(row['id']!=null&&row['id']!=expected)continue;
      final thumbnail=Uri.tryParse(row['thumbnail']?.toString()??'');
      result.add(DesktopEpisode(season,number,row['title']?.toString()??'Episode $number','$id:$season:$number',
        thumbnail:thumbnail!=null&&thumbnail.scheme=='https'&&thumbnail.host.isNotEmpty?thumbnail.toString():'',
        description:row['overview']?.toString()??'',airDate:row['released']?.toString()??''));
    }
    result.sort((a,b)=>a.season==b.season?a.number.compareTo(b.number):a.season.compareTo(b.season));
    return result;
  }
  @override void close()=>_client.close();
}

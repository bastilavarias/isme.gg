import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:ismegg/engine.dart';
import 'episode_model.dart';
import 'library_store.dart';

enum DesktopPage { home, movies, series, search, saved }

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
    if(page==DesktopPage.saved)return [];
    final q=query.trim();
    // Empty Search shows the actual top catalog, so filters remain useful.
    final types=page==DesktopPage.series?['series']:(page==DesktopPage.search||page==DesktopPage.home)?['movie','series']:['movie'];
    final batches=await Future.wait(types.map((type)=>_fetch(type,q)));
    final seen=<String>{};
    return batches.expand((x)=>x).where((m)=>seen.add(m.id)).toList();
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
      final logo=logoFromMeta(row);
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
        'genre':(row['genres']??row['genre']) is List
          ?((row['genres']??row['genre']) as List).map(field).where((g)=>g.isNotEmpty).join(', ')
          :field(row['genres']??row['genre']),'rating':field(row['imdbRating']),
      }));
      if(movies.length==50)break;
    }
    return movies;
  }
  Future<List<DesktopEpisode>> episodes(Movie movie)async{
    if(!RegExp(r'^imdb:tt[0-9]{7,10}$').hasMatch(movie.id))return [];
    final id=movie.id.substring(5);
    final response=await _client.get(Uri.https(host,'/meta/series/$id.json')).timeout(const Duration(seconds:15));
    if(response.statusCode!=200||response.bodyBytes.length>4*1024*1024)throw StateError('Episode list unavailable');
    final data=jsonDecode(response.body);
    final meta=data is Map?data['meta']:null;
    final rows=meta is Map?meta['videos']:null;
    if(rows is! List)return [];
    final result=<DesktopEpisode>[];
    for(final row in rows){
      if(row is! Map)continue;
      final season=row['season'],number=row['episode'];
      if(season is! int||number is! int||season<0||number<1)continue;
      final thumbnail=Uri.tryParse(row['thumbnail']?.toString()??'');
      result.add(DesktopEpisode(season,number,row['title']?.toString()??'Episode $number','$id:$season:$number',
        thumbnail:thumbnail!=null&&thumbnail.scheme=='https'&&thumbnail.host.isNotEmpty?thumbnail.toString():'',
        description:row['overview']?.toString()??''));
    }
    result.sort((a,b)=>a.season==b.season?a.number.compareTo(b.number):a.season.compareTo(b.season));
    return result;
  }
  @override void close()=>_client.close();
}

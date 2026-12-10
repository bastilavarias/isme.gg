import 'dart:convert';
import 'package:http/http.dart' as http;

/// Only an explicit, non-empty movie search can issue this direct request.
/// No Home refresh, persistent query cache, or arbitrary endpoint.
Future<List<Map<String,dynamic>>> directTmdbMovieSearch(http.Client client,String credential,String query)async{
  final term=query.trim(),token=credential.trim();
  if(term.isEmpty||term.length>120||token.isEmpty||token.length>2048)return [];
  final apiKey=RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(token);
  if(!apiKey&&!RegExp(r'^[A-Za-z0-9._~+/-]+=*$').hasMatch(token))return [];
  final request=http.Request('GET',Uri.https('api.themoviedb.org','/3/search/movie',{
    'query':term,'include_adult':'false','language':'en-US',if(apiKey)'api_key':token,
  }))..followRedirects=false;
  request.headers['Accept']='application/json';
  if(!apiKey)request.headers['Authorization']='Bearer $token';
  final response=await client.send(request).timeout(const Duration(seconds:8));
  if(response.statusCode!=200||(response.contentLength??0)>512*1024){
    await response.stream.listen((_){}).cancel();
    return [];
  }
  final bytes=await response.stream.timeout(const Duration(seconds:5)).fold<List<int>>(<int>[],(all,chunk){
    if(all.length+chunk.length>512*1024)throw const FormatException('Search response too large');
    return all..addAll(chunk);
  }).timeout(const Duration(seconds:8));
  final data=jsonDecode(utf8.decode(bytes));
  if(data is! Map||data['results'] is! List)return [];
  final seen=<int>{};
  String art(Object? value,String size)=>value is String&&RegExp(r'^/[A-Za-z0-9_-]+\.(jpg|jpeg|png|webp)$').hasMatch(value)
    ?'https://image.tmdb.org/t/p/$size$value':'';
  final results=<Map<String,dynamic>>[];
  for(final row in (data['results'] as List).whereType<Map<String,dynamic>>()){
    final id=row['id'],title=row['title'];
    if(row['adult']==true||id is! int||id<1||id>999999999||title is! String||title.trim().isEmpty||!seen.add(id))continue;
    final date=row['release_date'] is String?row['release_date'] as String:'';
    results.add({'id':'tmdb:movie:$id','tmdbId':id,'title':title,'type':'Movie',
      'releaseDate':date,'year':date.length>=4?date.substring(0,4):'',
      'description':row['overview'] is String?row['overview']:'',
      'poster':art(row['poster_path'],'w342'),'backdrop':art(row['backdrop_path'],'w780')});
    if(results.length>=20)break;
  }
  return results;
}

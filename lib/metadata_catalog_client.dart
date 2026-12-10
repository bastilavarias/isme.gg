import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog_region.dart';
import 'metadata_home.dart';

/// Metadata only. No credentials, arbitrary upstream URLs or playback requests.
class MetadataCatalogClient {
  static const configuredUrl=String.fromEnvironment('ISME_METADATA_BASE_URL');
  static const maxBytes=256*1024;
  final SharedPreferences prefs;
  final Uri? endpoint;
  final http.Client _client;
  MetadataCatalogClient(this.prefs,{String baseUrl=configuredUrl,http.Client? client})
      :endpoint=_endpoint(baseUrl),_client=client??http.Client();
  static Uri? _endpoint(String value){
    final uri=Uri.tryParse(value.trim());
    if(uri==null||uri.scheme!='https'||uri.host.isEmpty||uri.userInfo.isNotEmpty||
        uri.hasQuery||uri.hasFragment||(uri.path.isNotEmpty&&uri.path!='/'))return null;
    return uri.replace(path:'/v1/catalog/home');
  }
  bool get configured=>endpoint!=null;
  String _key(String region)=>'isme-metadata-home-v2:${sha256.convert(utf8.encode(endpoint.toString()))}:$region';
  MetadataHome? cached(String region){
    if(!configured||!CatalogRegion.supported(region))return null;
    try{
      final data=jsonDecode(prefs.getString(_key(region))??'null');
      if(data is! Map||data['saved'] is! int||data['body'] is! String)return null;
      final age=DateTime.now().millisecondsSinceEpoch-(data['saved'] as int);
      if(age<0||age>const Duration(hours:24).inMilliseconds)return null;
      return MetadataHome.parse(data['body'] as String,expectedRegion:region);
    }catch(_){return null;}
  }
  Future<MetadataHome> refresh(String region)async{
    final target=endpoint;
    if(target==null||!CatalogRegion.supported(region))throw StateError('Metadata endpoint unavailable');
    final request=http.Request('GET',target.replace(queryParameters:{'region':region}))
      ..followRedirects=false
      ..headers['Accept']='application/json';
    final response=await _client.send(request).timeout(const Duration(seconds:20));
    if(response.statusCode!=200||!((response.headers['content-type']??'').toLowerCase().contains('application/json'))||
        (response.contentLength??0)>maxBytes){
      final subscription=response.stream.listen((_){});
      await subscription.cancel();
      throw const FormatException('Invalid catalog response');
    }
    final bytes=await response.stream.timeout(const Duration(seconds:5)).fold<List<int>>(<int>[],(all,chunk){
      if(all.length+chunk.length>maxBytes)throw const FormatException('Catalog response too large');
      return all..addAll(chunk);
    }).timeout(const Duration(seconds:20));
    final body=utf8.decode(bytes);
    final home=MetadataHome.parse(body,expectedRegion:region);
    // A stale upstream snapshot must not acquire a fresh local TTL.
    if(response.headers['x-metadata-cache']!='STALE'){
      try{await prefs.setString(_key(region),jsonEncode({'saved':DateTime.now().millisecondsSinceEpoch,'body':body}));}catch(_){}
    }
    return home;
  }
  /// Fetch the canonical metadata record only for a selected title. A
  /// response must match the exact TMDB type and ID; never guess by name.
  Future<Map<String,dynamic>> titleDetails(String kind,int id)async{
    final target=endpoint;
    if(target==null||!const ['movie','tv'].contains(kind)||id<1||id>999999999){
      throw const FormatException('Invalid metadata identity');
    }
    final path='/v1/${kind=='movie'?'movies':'tv'}/$id';
    final request=http.Request('GET',target.replace(path:path))..followRedirects=false;
    request.headers['Accept']='application/json';
    final response=await _client.send(request).timeout(const Duration(seconds:8));
    if(response.statusCode!=200||(response.contentLength??0)>maxBytes){
      await response.stream.listen((_){}).cancel();
      throw const FormatException('Metadata unavailable');
    }
    final bytes=await response.stream.timeout(const Duration(seconds:5)).fold<List<int>>(<int>[],(all,chunk){
      if(all.length+chunk.length>maxBytes)throw const FormatException('Metadata response too large');
      return all..addAll(chunk);
    }).timeout(const Duration(seconds:8));
    final envelope=jsonDecode(utf8.decode(bytes));
    if(envelope is! Map<String,dynamic>||envelope['schema']!=1||envelope['mode']!='live'){
      throw const FormatException('Invalid metadata response');
    }
    final data=envelope['data'];
    if(data is! Map<String,dynamic>||data['id']!=id||data['media_type']!=kind){
      throw const FormatException('Metadata identity mismatch');
    }
    return data;
  }
  void close()=>_client.close();
}

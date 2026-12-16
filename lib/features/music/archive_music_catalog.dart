import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

final _item=RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,99}$');
final _file=RegExp(r'^[^/\\\x00-\x1f\x7f]{1,196}\.mp3$',caseSensitive:false);
bool archiveLicense(Object? raw){
  if(raw is! String)return false;
  final uri=Uri.tryParse(raw);
  if(uri==null||!['http','https'].contains(uri.scheme)||uri.host!='creativecommons.org'||uri.hasPort||uri.userInfo.isNotEmpty||uri.hasQuery||uri.hasFragment)return false;
  return RegExp(r'^/(?:licenses/(?:by|by-sa|by-nd|by-nc|by-nc-sa|by-nc-nd)/(?:1\.0|2\.0|2\.5|3\.0|4\.0)(?:/[a-z-]{2,12})?|publicdomain/zero/1\.0)/?$').hasMatch(uri.path);
}
String? archiveTrackId(String item,String file){
  if(!_item.hasMatch(item)||!_file.hasMatch(file))return null;
  final id='ia:$item:${base64Url.encode(utf8.encode(file)).replaceAll('=','')}';
  return id.length<=512?id:null;
}
String _label(Object? value,String fallback){
  final v=value is List&&value.isNotEmpty?value.first:value;
  if(v is! String||v.trim().isEmpty)return fallback;
  final s=v.trim().replaceAll(RegExp(r'\s+'),' ');
  return s.length>120?s.substring(0,120):s;
}
List<Map<String,String>> archiveTracks(String item,Map data,{int limit=5,String category=''}){
  if(!_item.hasMatch(item)||data['metadata'] is! Map||data['files'] is! List)return [];
  final metadata=data['metadata'] as Map;
  final license=metadata['licenseurl'];
  if(metadata['mediatype']!='audio'||!archiveLicense(license)||metadata['access-restricted-item']=='true'||metadata['access-restricted-item']==true||metadata['private']=='true'||metadata['private']==true)return [];
  final result=<Map<String,String>>[];
  for(final f in data['files'] as List){
    if(f is! Map||f['name'] is! String||!['MP3','VBR MP3'].contains(f['format'])||f['private']=='true'||f['private']==true)continue;
    if(f['licenseurl']!=null&&!archiveLicense(f['licenseurl']))continue;
    final name=f['name'] as String,id=archiveTrackId(item,name);
    if(id==null)continue;
    result.add({'id':id,'label':_label(f['title'],name.substring(0,name.length-4)),
      'channel':_label(f['creator'],_label(metadata['creator'],'Netlabel artist')),
      'category':category,'license':(f['licenseurl']??license) as String});
    if(result.length>=limit)break;
  }
  return result;
}
class ArchiveMusicCatalog{
  final http.Client _client;
  ArchiveMusicCatalog({http.Client? client}):_client=client??http.Client();
  Future<Map> _get(Uri uri)async{
    final req=http.Request('GET',uri)..followRedirects=false;
    final response=await _client.send(req).timeout(const Duration(seconds:12));
    if(response.statusCode!=200){await response.stream.listen((_){ }).cancel();throw StateError('Archive unavailable');}
    final bytes=<int>[];
    await for(final chunk in response.stream.timeout(const Duration(seconds:12))){
      if(bytes.length+chunk.length>4*1024*1024)throw const FormatException('Archive response too large');
      bytes.addAll(chunk);
    }
    final value=jsonDecode(utf8.decode(bytes));
    if(value is! Map)throw const FormatException('Archive response invalid');
    return value;
  }
  List<Map<String,String>>? _home;
  DateTime? _loaded;
  Future<List<Map<String,String>>> discover(String query)async{
    if(query.length>160)throw const FormatException('Search too long');
    final q=query.trim();
    if(q.isEmpty&&_home!=null&&DateTime.now().difference(_loaded!)<const Duration(minutes:10))return _home!;
    final phrase=q.replaceAll(RegExp(r'["\\:(){}\[\]*?~!^+|&]'),' ').trim();
    final base='collection:netlabels AND mediatype:audio AND licenseurl:*creativecommons.org*';
    final expression=phrase.isEmpty?base:'$base AND (title:"$phrase" OR creator:"$phrase" OR subject:"$phrase")';
    final uri=Uri.https('archive.org','/advancedsearch.php',{'q':expression,'fl[]':['identifier','licenseurl'],'rows':'18','sort[]':'downloads desc','output':'json'});
    final data=await _get(uri);
    final response=data['response'];
    if(response is! Map||response['docs'] is! List)throw const FormatException('Archive search unavailable');
    final docs=(response['docs'] as List).whereType<Map>().where((d)=>d['identifier'] is String&&_item.hasMatch(d['identifier'] as String)&&archiveLicense(d['licenseurl'])).take(10).toList();
    final tracks=<Map<String,String>>[];
    for(var i=0;i<docs.length;i+=5){
      final group=await Future.wait(docs.skip(i).take(5).map((d)async{
        final id=d['identifier'] as String;
        try{return archiveTracks(id,await _get(Uri.https('archive.org','/metadata/$id')),limit:4,category:q);}
        catch(_){return <Map<String,String>>[];}
      }));
      tracks.addAll(group.expand((x)=>x));
    }
    if(q.isEmpty){_home=tracks;_loaded=DateTime.now();}
    return tracks;
  }
  void close()=>_client.close();
}

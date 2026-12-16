import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'music_queue.dart';

/// Public metadata only, independent of the native audio transport.
class MusicCatalogTrack {
  final String id,title,channel,category;
  final DateTime? published;
  const MusicCatalogTrack(this.id,this.title,this.channel,{this.category='',this.published});
  String get thumbnail=>'https://i.ytimg.com/vi/$id/mqdefault.jpg';
  MusicTrack get track=>MusicTrack(id,title.length>120?title.substring(0,120):title,channel:channel.length>120?channel.substring(0,120):channel);
  Map<String,String> get saved=>{'id':id,'label':track.label};
}

class MusicCatalogResult {
  final List<MusicCatalogTrack> tracks;
  final String source;
  final String? notice;
  const MusicCatalogResult(this.tracks,this.source,{this.notice});
}

class MusicCatalogCredentials {
  final String key,packageName,certificate;
  const MusicCatalogCredentials(this.key,this.packageName,this.certificate);
  bool get configured=>key.isNotEmpty&&packageName.isNotEmpty&&certificate.isNotEmpty;
}

class _MusicFeed {
  final String id,category;
  const _MusicFeed(this.id,this.category);
}

const _feeds=[
  _MusicFeed('UC_aEa8K-EOJ3D6gOs7HcyNg','Electronic'),
  _MusicFeed('UCJ6td3C9QlPO9O_J5dF4ZzA','Electronic'),
  _MusicFeed('UCIWZ1_W5BqsvW9fm1cYFPpQ','OPM'),
  _MusicFeed('UCdfq8-581QVUtVsa8ChVnDQ','OPM'),
  _MusicFeed('UCDPM_n1atn2ijUwHd0NNRQw','Pop'),
];

String _text(String value)=>value.replaceAll(RegExp(r'\s+'),' ').trim();

/// The documented public Atom feeds are finite, not a global search index.
List<MusicCatalogTrack> parseMusicFeed(String body,String category){
  if(body.length>524288||body.contains('<!DOCTYPE')||body.contains('<!ENTITY')){
    throw const FormatException('Invalid public music feed');
  }
  final root=XmlDocument.parse(body).rootElement;
  if(root.name.local!='feed')throw const FormatException('Invalid public music feed');
  const atom='http://www.w3.org/2005/Atom',yt='http://www.youtube.com/xml/schemas/2015';
  final items=<MusicCatalogTrack>[];
  for(final e in root.findElements('entry',namespace:atom).take(30)){
    final id=e.getElement('videoId',namespace:yt)?.innerText.trim()??'';
    final title=_text(e.getElement('title',namespace:atom)?.innerText??'');
    final channel=_text(e.getElement('author',namespace:atom)?.getElement('name',namespace:atom)?.innerText??'');
    final published=DateTime.tryParse(e.getElement('published',namespace:atom)?.innerText??'');
    if(validMusicVideoId(id)&&title.isNotEmpty&&title.length<=500){
      items.add(MusicCatalogTrack(id,title,channel,category:category,published:published));
    }
  }
  return items;
}

String decodeCatalogTitle(String value)=>value.replaceAllMapped(
  RegExp(r'&(?:amp|quot|apos|lt|gt|#\d+|#x[0-9A-Fa-f]+);'),(m){
    final token=m.group(0)!;
    const named={'&amp;':'&','&quot;':'"','&apos;':"'",'&lt;':'<','&gt;':'>'};
    if(named.containsKey(token))return named[token]!;
    final raw=token.substring(token.startsWith('&#x')?3:2,token.length-1);
    final code=int.tryParse(raw,radix:token.startsWith('&#x')?16:10);
    return code!=null&&code>0&&code<=0x10ffff&&!(code>=0xd800&&code<=0xdfff)?String.fromCharCode(code):token;
  });

List<MusicCatalogTrack> parseMusicSearch(String body){
  final decoded=jsonDecode(body);
  if(decoded is! Map||decoded['items'] is! List)throw const FormatException('Invalid YouTube response');
  final tracks=<MusicCatalogTrack>[],seen=<String>{};
  for(final entry in (decoded['items'] as List).take(50)){
    if(entry is! Map||entry['id'] is! Map||entry['snippet'] is! Map)continue;
    final id=entry['id']['videoId'],snippet=entry['snippet'] as Map;
    final raw=snippet['title'],channel=snippet['channelTitle'];
    if(id is! String||!validMusicVideoId(id)||raw is! String||raw.isEmpty||raw.length>500||!seen.add(id))continue;
    tracks.add(MusicCatalogTrack(id,_text(decodeCatalogTitle(raw)),channel is String?_text(decodeCatalogTitle(channel)):'',
      published:DateTime.tryParse(snippet['publishedAt'] is String?snippet['publishedAt'] as String:'')));
  }
  return tracks;
}

List<MusicCatalogTrack> filterMusicCatalog(Iterable<MusicCatalogTrack> items,String query){
  final words=query.toLowerCase().trim().split(RegExp(r'\s+')).where((s)=>s.isNotEmpty).toList();
  final seen=<String>{};
  return items.where((t){
    final haystack='${t.title} ${t.channel} ${t.category}'.toLowerCase();
    return words.every(haystack.contains)&&seen.add(t.id);
  }).toList(growable:false);
}

typedef PublicMusicSearch=Future<List<MusicCatalogTrack>> Function(String query);

/// Search the public YouTube video index rather than treating a few channel
/// feeds as a global catalog. Results remain metadata, not playable promises.
Future<List<MusicCatalogTrack>> searchPublicMusic(String query)async{
  final yt=YoutubeExplode();
  try{
    final hits=await yt.search.search('$query music').timeout(const Duration(seconds:18));
    final seen=<String>{};
    return hits.where((v)=>!v.isLive&&validMusicVideoId(v.id.value)&&
      v.title.trim().isNotEmpty&&seen.add(v.id.value)).take(40).map((v)=>
        MusicCatalogTrack(v.id.value,_text(v.title),_text(v.author),published:v.uploadDate)).toList();
  }finally{yt.close();}
}

class MusicCatalogRepository {
  final http.Client _client;
  final MusicCatalogCredentials credentials;
  final PublicMusicSearch publicSearch;
  List<MusicCatalogTrack>? _cached;
  DateTime? _loadedAt;
  Future<List<MusicCatalogTrack>>? _loading;
  String? _feedNotice;
  bool _closed=false;
  MusicCatalogRepository({required this.credentials,http.Client? client,this.publicSearch=searchPublicMusic}):_client=client??http.Client();

  Future<String> _get(Uri url,{Map<String,String> headers=const {}})async{
    final request=http.Request('GET',url)..followRedirects=false..headers.addAll(headers);
    final response=await _client.send(request).timeout(const Duration(seconds:12));
    if(response.statusCode!=200){
      final sub=response.stream.listen((_){});
      await sub.cancel();
      throw StateError('Music metadata unavailable (${response.statusCode})');
    }
    final bytes=<int>[];
    await for(final chunk in response.stream.timeout(const Duration(seconds:12))){
      if(bytes.length+chunk.length>524288)throw const FormatException('Music response too large');
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes);
  }

  Future<List<MusicCatalogTrack>> _loadFeeds()async{
    final result=await Future.wait(_feeds.map((feed)async{
      try{
        final url=Uri.https('www.youtube.com','/feeds/videos.xml',{'channel_id':feed.id});
        return parseMusicFeed(await _get(url),feed.category);
      }catch(_){return null;}
    }));
    final tracks=result.whereType<List<MusicCatalogTrack>>().expand((t)=>t).toList();
    if(tracks.isEmpty&&result.every((r)=>r==null))throw StateError('Public music feeds unavailable');
    tracks.sort((a,b)=>(b.published??DateTime.fromMillisecondsSinceEpoch(0)).compareTo(a.published??DateTime.fromMillisecondsSinceEpoch(0)));
    _feedNotice=result.any((r)=>r==null)?'Some music channels are temporarily unavailable.':null;
    _cached=filterMusicCatalog(tracks,'');_loadedAt=DateTime.now();
    return _cached!;
  }

  Future<List<MusicCatalogTrack>> _publicCatalog()async{
    if(_cached!=null&&_loadedAt!=null&&DateTime.now().difference(_loadedAt!)<const Duration(minutes:10))return _cached!;
    final active=_loading;
    if(active!=null)return active;
    final load=_loadFeeds();_loading=load;
    try{return await load;}finally{_loading=null;}
  }

  Future<MusicCatalogResult> discover(String input)async{
    if(_closed)throw StateError('Music catalog closed');
    final query=input.trim();
    if(query.length>160)throw const FormatException('Search is too long');
    String? notice;
    if(credentials.configured&&query.isNotEmpty){
      try{
        final uri=Uri.https('www.googleapis.com','/youtube/v3/search',{
          'part':'snippet','q':query,'type':'video','videoCategoryId':'10',
          'videoEmbeddable':'true','maxResults':'50','safeSearch':'moderate',
        });
        final result=parseMusicSearch(await _get(uri,headers:{
          'X-Goog-Api-Key':credentials.key,'X-Android-Package':credentials.packageName,
          'X-Android-Cert':credentials.certificate,
        }));
        return MusicCatalogResult(result,'YouTube music videos');
      }catch(_){/* Fall back to public video search, never forward API credentials. */}
    }
    if(query.isNotEmpty){
      try{
        final results=await publicSearch(query).timeout(const Duration(seconds:20));
        return MusicCatalogResult(results,'YouTube search');
      }catch(_){notice='YouTube search is temporarily unavailable. Showing recent channel matches only.';}
    }
    final tracks=filterMusicCatalog(await _publicCatalog(),query);
    return MusicCatalogResult(tracks,'Recent music-channel uploads',notice:[notice,_feedNotice].whereType<String>().join(' ').trim().isEmpty?null:[notice,_feedNotice].whereType<String>().join(' '));
  }
  void close(){_closed=true;_client.close();}
}

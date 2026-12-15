import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg/features/music/music_catalog_repository.dart';
import 'package:ismegg/features/music/music_queue.dart';

const _id='W4mhDURYxYc';
const feed='''<feed xmlns="http://www.w3.org/2005/Atom" xmlns:yt="http://www.youtube.com/xml/schemas/2015">
<entry><yt:videoId>W4mhDURYxYc</yt:videoId><title>Artist &amp; Song</title><author><name>Label</name></author><published>2026-12-10T12:00:00Z</published></entry>
<entry><yt:videoId>invalid</yt:videoId><title>Ignore me</title></entry>
</feed>''';
void main(){
  test('public Atom feeds preserve the actual video ID, title and channel',(){
    final tracks=parseMusicFeed(feed,'OPM');
    expect(tracks.length,1);
    expect(tracks.single.id,_id);
    expect(tracks.single.title,'Artist & Song');
    expect(tracks.single.channel,'Label');
    expect(tracks.single.thumbnail,'https://i.ytimg.com/vi/$_id/mqdefault.jpg');
    expect(filterMusicCatalog(tracks,'artist song').length,1);
    expect(filterMusicCatalog(tracks,'OPM').length,1);
    expect(filterMusicCatalog(tracks,'other'),isEmpty);
    expect(()=>parseMusicFeed('<!DOCTYPE feed [<!ENTITY x SYSTEM "file:///tmp/x">]><feed/>',''),throwsFormatException);
  });
  test('keyless discovery stays in direct public metadata feeds and queues real IDs',()async{
    final requests=<Uri>[];
    final repo=MusicCatalogRepository(credentials:const MusicCatalogCredentials('','',''),
      client:MockClient((request)async{
        requests.add(request.url);
        expect(request.url.host,'www.youtube.com');
        expect(request.url.path,'/feeds/videos.xml');
        expect(request.headers.containsKey('X-Goog-Api-Key'),isFalse);
        return http.Response(feed,200);
      }));
    addTearDown(repo.close);
    final result=await repo.discover('Artist');
    expect(result.tracks.length,1);
    expect(result.notice,contains('not the full YouTube catalog'));
    final queue=MusicQueue(result.tracks.map((t)=>t.track).toList(),0);
    expect(queue.tracks.single.id,_id);
    await repo.discover('Song');
    expect(requests.length,5); // second search uses cached feed results
  });
  test('configured official search requests embeddable music videos with isolated credentials',()async{
    final repo=MusicCatalogRepository(credentials:const MusicCatalogCredentials('test-key','gg.isme.test','CERT'),
      client:MockClient((request)async{
        expect(request.url.host,'www.googleapis.com');
        expect(request.url.path,'/youtube/v3/search');
        expect(request.url.queryParameters['q'],'A&B');
        expect(request.url.queryParameters['videoCategoryId'],'10');
        expect(request.url.queryParameters['videoEmbeddable'],'true');
        expect(request.headers['X-Goog-Api-Key'],'test-key');
        expect(request.headers['X-Android-Package'],'gg.isme.test');
        expect(request.url.toString(),isNot(contains('test-key')));
        return http.Response(jsonEncode({'items':[{'id':{'videoId':_id},'snippet':{'title':'A &amp; B','channelTitle':'Artist'}}]}),200);
      }));
    addTearDown(repo.close);
    final result=await repo.discover('A&B');
    expect(result.source,'YouTube music videos');
    expect(result.tracks.single.title,'A & B');
    expect(result.notice,isNull);
  });
  test('failed full search falls back to public feeds without forwarding API credentials',()async{
    final repo=MusicCatalogRepository(credentials:const MusicCatalogCredentials('test-key','gg.isme.test','CERT'),
      client:MockClient((request)async{
        if(request.url.host=='www.googleapis.com')return http.Response('quota exceeded',403);
        expect(request.headers.containsKey('X-Goog-Api-Key'),isFalse);
        return http.Response(feed,200);
      }));
    addTearDown(repo.close);
    final result=await repo.discover('Artist');
    expect(result.tracks.length,1);
    expect(result.notice,contains('Full catalog search is temporarily unavailable'));
  });
}

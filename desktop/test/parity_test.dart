import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg/platform_rail.dart' show PlatformBrand;
import 'package:ismegg_desktop/desktop_updates.dart';
import 'package:ismegg_desktop/library_store.dart';
import 'package:ismegg_desktop/metadata.dart';
import 'package:ismegg_desktop/playback_preferences.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('SQLite migration is transactional, persists updates and never reimports cleared history',()async{
    SharedPreferences.setMockInitialValues({
      'desktop.saved.v1':['saved-json'],'desktop.watched.v1':['watched-json'],
      'desktop.resume.imdb:tt1234567:':120,'desktop.region':'PH',
    });
    final prefs=await SharedPreferences.getInstance();
    final root=await Directory.systemTemp.createTemp('isme-library-test-');
    final path='${root.path}/library.sqlite3';
    try{
      var db=await DesktopLibrary.open(prefs,path:path,factory:databaseFactoryFfiNoIsolate);
      expect(db.getStringList('desktop.saved.v1'),['saved-json']);
      expect(db.getInt('desktop.resume.imdb:tt1234567:'),120);
      expect(db.get('desktop.region'),isNull);
      await db.apply({'desktop.resume.imdb:tt1234567:':null,'desktop.watched.v1':null,
        'desktop.saved.v1':['new-json']});
      await db.close();
      db=await DesktopLibrary.open(prefs,path:path,factory:databaseFactoryFfiNoIsolate);
      expect(db.getStringList('desktop.saved.v1'),['new-json']);
      expect(db.getInt('desktop.resume.imdb:tt1234567:'),isNull);
      expect(db.getStringList('desktop.watched.v1'),isNull);
      expect(prefs.getInt('desktop.resume.imdb:tt1234567:'),120,reason:'Legacy backup retained');
      await db.close();
    }finally{await root.delete(recursive:true);}
  });
  test('provider discovery uses exact region and canonical IMDb identity',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    final paths=<String>[];
    final client=MockClient((request)async{
      expect(request.headers['Authorization'],'Bearer fake-token');
      paths.add(request.url.path);
      Object data;
      switch(request.url.path){
        case '/3/watch/providers/movie':
        case '/3/watch/providers/tv':
          expect(request.url.queryParameters['watch_region'],'PH');
          data={'results':[{'provider_id':8,'provider_name':'Netflix','logo_path':'/logo.png'}]};
          break;
        case '/3/discover/movie':
          expect(request.url.queryParameters['watch_region'],'PH');
          expect(request.url.queryParameters['with_watch_providers'],'8');
          expect(request.url.queryParameters['with_watch_monetization_types'],'flatrate');
          data={'results':[{'id':123,'title':'Fixture','release_date':'2026-01-01','genre_ids':[28]}]};
          break;
        case '/3/movie/123/external_ids':
          data={'imdb_id':'tt1234567'};break;
        case '/3/movie/123/watch/providers':
          data={'results':{'PH':{'flatrate':[{'provider_name':'Netflix'}]},
            'US':{'rent':[{'provider_name':'Netflix'}]}}};break;
        default: return http.Response('{}',404);
      }
      return http.Response(jsonEncode(data),200);
    });
    final metadata=DesktopMetadata(prefs,client:client,credential:'fake-token');
    final platforms=await metadata.platforms('PH');
    expect(platforms.single.movie,isTrue);
    expect(platforms.single.tv,isTrue);
    final brand=PlatformBrand.brands.firstWhere((b)=>b.key=='netflix');
    final movies=await metadata.platformCatalog(brand,'movie','PH',platforms);
    expect(movies.single.id,'imdb:tt1234567');
    expect(movies.single.tmdbId,123);
    expect(movies.single.rating,isEmpty,reason:'TMDB votes are not IMDb ratings');
    final results=await Future.wait([metadata.brandsFor(movies.single,'PH'),metadata.brandsFor(movies.single,'US')]);
    expect(results.first.map((b)=>b.key),['netflix']);
    expect(results.last,isEmpty,reason:'Rent-only listings are not subscription badges');
    expect(paths.where((p)=>p=='/3/movie/123/watch/providers'),hasLength(1));
    expect(prefs.getKeys().any((k)=>k.contains('fake-token')),isFalse);
    metadata.close();
  });
  test('release selection excludes Android, prereleases and missing installer',(){
    Map<String,Object> row(String tag,{bool pre=false,bool installer=true})=>{
      'tag_name':tag,'draft':false,'prerelease':pre,
      'assets':[if(installer){'name':'ismegg-desktop-setup.exe'}],
    };
    final release=DesktopUpdates.select([row('v99.0.0'),row('desktop-v0.3.0',pre:true),
      row('desktop-v0.4.0',installer:false),row('desktop-v0.2.0')],'0.1.0');
    expect(release?.version,'0.2.0');
    expect(release?.url.host,'github.com');
  });
  test('subtitle preference recognizes Filipino and English aliases',(){
    final tracks=[SubtitleTrack('1','English','en'),SubtitleTrack('2','Tagalog','tgl')];
    expect(DesktopPlaybackPreferences.choose(tracks,'fil')?.id,'2');
    expect(DesktopPlaybackPreferences.choose(tracks,'eng')?.id,'1');
    expect(DesktopPlaybackPreferences.choose(tracks,'off')?.id,'no');
    expect(DesktopPlaybackPreferences.choose(tracks,'auto'),isNull);
  });
}

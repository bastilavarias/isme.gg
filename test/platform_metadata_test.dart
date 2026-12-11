import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/platform_metadata.dart';
import 'package:ismegg/platform_rail.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/mobile/mobile_discovery.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  final netflix=PlatformBrand.brands.firstWhere((b)=>b.key=='netflix');
  test('regional discovery changes catalogs only',(){
    expect(mobileCategoriesFor('GLOBAL').map((t)=>t.name),['Movies','TV Series','Anime']);
    for(final entry in regionalDiscoveryNames.entries){
      final tiles=mobileCategoriesFor(entry.key);
      expect(tiles.map((t)=>t.name),['Movies','TV Series','Anime',entry.value]);
      expect(tiles.last.collections,['region_movies','region_tv']);
    }
  });
  test('shared directory, platform titles, cache isolation and badges use only central HTTPS',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    int calls=0;
    final client=PlatformMetadata(prefs,baseUrl:'https://metadata.example',client:MockClient((request)async{
      calls++;
      expect(request.url.host,'metadata.example');
      expect(request.headers.containsKey('Authorization'),isFalse);
      final q=request.url.queryParameters;
      final region=q['region'];
      Object data;
      switch(request.url.path){
        case '/v1/platforms':
          data={'region':region,'providers':[{'id':8,'name':'Netflix','logo':'/n.png','movie':true,'tv':true}]};
          break;
        case '/v1/catalog/platform':
          expect(q['platform'],'netflix');
          data={'region':region,'platform':'netflix','kind':q['kind'],'row':q['row'],
            'items':[{'id':region=='JP'?123:456,'media_type':'movie','title':'Movie $region','release_date':'2024-01-01','poster_path':'/p.jpg'}]};
          break;
        case '/v1/platform/availability':
          data={'region':region,'kind':q['kind'],'id':int.parse(q['id']!),'brands':['netflix']};
          break;
        default: throw StateError('Unexpected endpoint');
      }
      return http.Response(jsonEncode({'schema':1,'mode':'live','data':data}),200,headers:{'content-type':'application/json'});
    }));
    addTearDown(client.close);
    final providers=await client.directory('JP');
    expect(providers.single.movie,isTrue);
    expect(client.brandForIds('JP',[8],'movie'),netflix);
    expect((await client.directory('GLOBAL')).single.movie,isFalse);
    final jp=await client.catalog('JP',netflix,'movie','popular');
    expect(jp.movies.single.id,'tmdb:movie:123');
    expect(jp.movies.single.poster,'https://image.tmdb.org/t/p/w342/p.jpg');
    expect((await client.catalog('JP',netflix,'movie','popular',mode:'cached')).movies.single.id,jp.movies.single.id);
    expect((await client.catalog('PH',netflix,'movie','popular',mode:'cached')).cacheHit,isFalse);
    expect((await client.catalog('PH',netflix,'movie','popular')).movies.single.id,'tmdb:movie:456');
    expect((await client.brandsFor(jp.movies.single,'JP')).single.key,'netflix');
    expect(calls,5);
  });
  test('wrong region, wrong media identity and fixtures never enter client catalog',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    for(final variant in ['region','kind','fixture']){
      final client=PlatformMetadata(prefs,baseUrl:'https://metadata.example',client:MockClient((_)async{
        return http.Response(jsonEncode({'schema':1,'mode':variant=='fixture'?'fixture':'live','data':{
          'region':variant=='region'?'PH':'JP','platform':'netflix','row':'popular','kind':'movie',
          'items':[{'id':123,'media_type':variant=='kind'?'tv':'movie','title':'Fixture'}]}}),200,headers:{'content-type':'application/json'});
      }));
      await expectLater(client.catalog('JP',netflix,'movie','popular'),throwsFormatException);
      expect((await client.catalog('JP',netflix,'movie','popular',mode:'cached')).movies,isEmpty);
      client.close();
    }
  });
  test('unavailable endpoint is not a confirmed empty catalog',()async{
    SharedPreferences.setMockInitialValues({});
    final client=PlatformMetadata(await SharedPreferences.getInstance(),baseUrl:'https://metadata.example',client:MockClient((_)async=>http.Response('{}',503)));
    addTearDown(client.close);
    await expectLater(client.catalog('JP',netflix,'movie','popular'),throwsFormatException);
    expect(await client.brandsFor(const Movie(id:'tmdb:movie:123',title:'Test',tmdbId:123),'JP'),isEmpty);
  });
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/home_metadata_adapter.dart';
import 'package:ismegg/home_sections.dart';
import 'package:ismegg/metadata_catalog_client.dart';
import 'package:ismegg/metadata_home.dart';

String home(String region)=>jsonEncode({'schema':1,'mode':'live','data':{'region':region,'rows':[
  {'key':'weekly_movies','label':'Weekly movies','items':[
    for(var i=1;i<=10;i++){'id':i,'media_type':'movie','title':'Synthetic $i','release_date':'2024-01-01','poster_path':'/poster.jpg','backdrop_path':'/backdrop.jpg'},
  ]},
]}});
void main(){
  testWidgets('only dropdown is new UI, no replacement poster or outage warning',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:HomeRegionSelector(prefs:prefs,onChanged:(){}))));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButton<String>),findsOneWidget);
    expect(find.byType(AlertDialog),findsNothing);
    expect(find.byType(ListView),findsNothing);
    expect(find.textContaining('unavailable'),findsNothing);
  });
  testWidgets('region selector fits narrow phones with long region labels',(tester)async{
    tester.view.physicalSize=const Size(320,640);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'isme-catalog-region-v1':'GB'});
    final prefs=await SharedPreferences.getInstance();
    var changes=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Padding(
      padding:const EdgeInsets.symmetric(horizontal:16),
      child:HomeRegionSelector(prefs:prefs,onChanged:()=>changes++),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('United Kingdom'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Philippines').last);
    await tester.pumpAndSettle();
    expect(prefs.getString('isme-catalog-region-v1'),'PH');
    expect(changes,1);
    expect(tester.takeException(),isNull);
  });
  test('metadata adapts to existing ranked shelf key, model, art and order',(){
    final snapshots=HomeMetadataAdapter.snapshots(MetadataHome.parse(home('GLOBAL'),expectedRegion:'GLOBAL'));
    expect(snapshots.keys,['weekly_movies']);
    final row=snapshots['weekly_movies']!;
    expect(row.source,'tmdb_weekly');
    expect(row.movies.length,10);
    expect(row.movies.first.id,'tmdb:movie:1');
    expect(row.movies.first.backdrop,'https://image.tmdb.org/t/p/w780/backdrop.jpg');
    final verified=<String>{};
    rememberWeekly(verified,'weekly_movies',row);
    expect(isRankedSection(homeSections(verified)['weekly_movies']!),isTrue);
  });
  test('selected record uses exact metadata identity; conflicting IDs and years fail',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    var data=<String,dynamic>{'id':1,'media_type':'movie','imdb_id':'tt1234567','release_date':'2024-01-01','runtime':90};
    final client=MetadataCatalogClient(prefs,baseUrl:'https://metadata.example.test',
      client:MockClient((request)async{
        expect(request.url.path,'/v1/movies/1');
        return http.Response(jsonEncode({'schema':1,'mode':'live','data':data}),200,headers:{'content-type':'application/json'});
      }));
    final adapter=HomeMetadataAdapter(prefs,client:client);
    addTearDown(adapter.close);
    final movie=HomeMetadataAdapter.snapshots(MetadataHome.parse(home('GLOBAL'),expectedRegion:'GLOBAL'))['weekly_movies']!.movies.first;
    expect((await adapter.resolveTitle(movie)).id,'imdb:tt1234567');
    data={...data,'id':2};
    await expectLater(adapter.resolveTitle(movie),throwsFormatException);
    data={...data,'id':1,'release_date':'2001-01-01'};
    await expectLater(adapter.resolveTitle(movie),throwsFormatException);
  });
  test('failed service refresh stays silent and cached shelves survive',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    var offline=false;
    final client=MetadataCatalogClient(prefs,baseUrl:'https://metadata.example.test',client:MockClient((_)async=>offline?
      http.Response('',503):http.Response(home('GLOBAL'),200,headers:{'content-type':'application/json'})));
    final adapter=HomeMetadataAdapter(prefs,client:client);
    addTearDown(adapter.close);
    expect(await adapter.refresh('GLOBAL'),isNotNull);
    offline=true;
    expect(await adapter.refresh('GLOBAL'),isNull);
    expect(adapter.cached('GLOBAL')?.region,'GLOBAL');
    expect(adapter.cached('PH'),isNull);
  });
}

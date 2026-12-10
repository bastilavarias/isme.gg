import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/metadata_catalog_client.dart';

String body(String region,{String mode='live'})=>jsonEncode({
  'schema':1,'mode':mode,'data':{'region':region,'rows':[
    {'key':'weekly_movies','label':'Top 10','items':[
      for(var i=1;i<=10;i++){'id':i,'media_type':'movie','title':'Synthetic title $i','poster_path':'/poster.jpg'},
    ]},
  ]},
});
void main(){
  test('authorized HTTPS, region-keyed cache, and offline snapshot',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    final client=MetadataCatalogClient(prefs,baseUrl:'https://metadata.example.test',
      client:MockClient((request)async{
        expect(request.url.path,'/v1/catalog/home');
        expect(request.url.queryParameters.keys,['region']);
        return http.Response(body(request.url.queryParameters['region']!),200,
          headers:{'content-type':'application/json','x-metadata-cache':'HIT'});
      }));
    addTearDown(client.close);
    expect(client.cached('PH'),isNull);
    final home=await client.refresh('PH');
    expect(home.shelves.single.items.length,10);
    expect(home.shelves.single.label,'Top 10 movies this week · TMDB');
    expect(home.shelves.single.items.first.poster,'https://image.tmdb.org/t/p/w342/poster.jpg');
    expect(client.cached('PH')?.region,'PH');
    expect(client.cached('JP'),isNull);
    await client.refresh('JP');
    expect(client.cached('PH')?.region,'PH');
    expect(client.cached('JP')?.region,'JP');
  });
  test('invalid endpoint, fixtures and mismatched region rejected',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    final insecure=MetadataCatalogClient(prefs,baseUrl:'http://example.test');
    addTearDown(insecure.close);
    expect(insecure.configured,isFalse);
    for(final response in [body('PH',mode:'fixture'),body('JP')]){
      final client=MetadataCatalogClient(prefs,baseUrl:'https://metadata.example.test',
        client:MockClient((_)async=>http.Response(response,200,headers:{'content-type':'application/json'})));
      await expectLater(client.refresh('PH'),throwsFormatException);
      expect(client.cached('PH'),isNull);
      client.close();
    }
  });
  test('stale upstream response does not extend local cache lifetime',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    final client=MetadataCatalogClient(prefs,baseUrl:'https://metadata.example.test',
      client:MockClient((_)async=>http.Response(body('PH'),200,
        headers:{'content-type':'application/json','x-metadata-cache':'STALE'})));
    addTearDown(client.close);
    expect((await client.refresh('PH')).region,'PH');
    expect(client.cached('PH'),isNull);
  });
}

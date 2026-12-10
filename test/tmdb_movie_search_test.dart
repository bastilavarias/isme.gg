import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg/tmdb_movie_search.dart';

void main(){
  test('only nonempty explicit search uses credential and fixed metadata endpoint',()async{
    var calls=0;
    final client=MockClient((request)async{
      calls++;
      expect(request.url.host,'api.themoviedb.org');
      expect(request.url.path,'/3/search/movie');
      expect(request.url.queryParameters['query'],'Example');
      expect(request.headers['authorization'],'Bearer test.token.value');
      return http.Response(jsonEncode({'results':[
        {'id':1,'title':'Example','poster_path':'/sample.jpg'},
        {'id':1,'title':'Duplicate'},
        {'id':2,'title':'Excluded','adult':true},
      ]}),200);
    });
    addTearDown(client.close);
    expect(await directTmdbMovieSearch(client,'test.token.value',' '),isEmpty);
    expect(await directTmdbMovieSearch(client,'','Example'),isEmpty);
    expect(calls,0);
    final results=await directTmdbMovieSearch(client,'test.token.value',' Example ');
    expect(calls,1);
    expect(results.single['id'],'tmdb:movie:1');
  });
}

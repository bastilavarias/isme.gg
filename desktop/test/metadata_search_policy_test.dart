import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../lib/metadata.dart';

void main(){
  test('Home and availability cannot issue direct requests in search-only mode',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    final paths=<String>[];
    final service=DesktopMetadata(prefs,credential:'test.token.value',searchOnly:true,
      client:MockClient((request)async{
        paths.add(request.url.path);
        return http.Response(jsonEncode({'results':[]}),200);
      }));
    addTearDown(service.close);
    expect(await service.weekly('movie'),isEmpty);
    expect(await service.discover('tv',{}),isEmpty);
    expect(await service.platforms('PH'),isEmpty);
    expect(paths,isEmpty);
    expect(await service.searchTitles('   '),isEmpty);
    expect(paths,isEmpty);
    expect(await service.searchTitles('Example'),isEmpty);
    expect(paths,['/3/search/multi']);
    expect(prefs.getKeys().where((key)=>key.contains('Example')),isEmpty);
  });
}

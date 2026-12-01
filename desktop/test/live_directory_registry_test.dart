import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg_desktop/live_directory_registry.dart';
import 'package:ismegg_desktop/live_publisher.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  final one=Uri.parse('https://one.example/directory.json');
  final two=Uri.parse('https://two.example/directory.json');
  final now=DateTime.utc(2026,12,1,12);

  PublisherDirectory directory(http.Client client)=>PublisherDirectory(client:client,clock:()=>now);
  String payload(String host,{String id='channel-1'})=>jsonEncode({'version':1,'broadcasts':[
    {'contentId':id,'eventId':'123','nativePlayback':true,'expiresAt':'2026-12-01T13:00:00Z',
      'sources':[{'label':host,'protocol':'hls','url':'https://$host/live.m3u8'}]},
  ]});

  test('configured defaults persist once overridden, including an empty list',()async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    final first=LiveDirectoryRegistry(prefs:prefs,defaults:one.toString());
    expect(first.endpoints,[one]);
    await first.configure([two]);
    first.close();
    final reopened=LiveDirectoryRegistry(prefs:prefs,defaults:one.toString());
    expect(reopened.endpoints,[two]);
    await reopened.configure([]);
    reopened.close();
    final disabled=LiveDirectoryRegistry(prefs:prefs,defaults:one.toString());
    addTearDown(disabled.close);
    expect(disabled.endpoints,isEmpty);
  });

  test('loads multiple directories, merges event sources and rejects ambiguous IDs',()async{
    final requested=<Uri>[];
    final registry=LiveDirectoryRegistry(defaults:'$one,$two',factory:()=>directory(MockClient((req)async{
      requested.add(req.url);
      return http.Response(payload(req.url.host),200);
    })));
    addTearDown(registry.close);
    await Future.wait([registry.refresh(),registry.refresh()]);
    expect(requested,[one,two]);
    expect(registry.count,2);
    expect((await registry.sources('123')).map((f)=>f.uri.host),['one.example','two.example']);
    expect(await registry.content('channel-1'),isEmpty);
    expect(await registry.sources('999'),isEmpty);
    await registry.configure([one]);
    expect((await registry.content('channel-1')).single.uri.host,'one.example');
  });

  test('an unavailable directory does not hide working sources',()async{
    final registry=LiveDirectoryRegistry(defaults:'$one,$two',factory:()=>directory(MockClient((req)async=>
      req.url==one?http.Response(payload('one.example'),200):http.Response('',503))));
    addTearDown(registry.close);
    await registry.refresh();
    expect(registry.failures,1);
    expect((await registry.sources('123')).single.uri.host,'one.example');
  });

  test('only public HTTPS directory URLs can be saved',(){
    expect(LiveDirectoryRegistry.normalize([
      one.toString(),one.toString(),'http://one.example','https://u:p@one.example/',
      'https://one.example/?token=secret','https://one.example/#x',two.toString(),
    ]),[one,two]);
  });
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/metadata_catalog_client.dart';
import 'package:ismegg/regional_catalog_panel.dart';

void main(){
  testWidgets('optional service outage never displays error banner or loading bar',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    final service=MetadataCatalogClient(prefs,baseUrl:'https://metadata.example.test',
      client:MockClient((_)async=>http.Response('Unavailable',503)));
    addTearDown(service.close);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:RegionalCatalogPanel(prefs:prefs,client:service))));
    await tester.pumpAndSettle();
    expect(find.text('Content region'),findsOneWidget);
    expect(find.textContaining('unavailable'),findsNothing);
    expect(find.text('Retry'),findsNothing);
    expect(find.byType(LinearProgressIndicator),findsNothing);
  });
  testWidgets('failed refresh retains validated cached region',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    var offline=false;
    final service=MetadataCatalogClient(prefs,baseUrl:'https://metadata.example.test',
      client:MockClient((request)async=>offline?http.Response('',503):http.Response(jsonEncode({
        'schema':1,'mode':'live','data':{'region':request.url.queryParameters['region'],'rows':[
          {'key':'trending','label':'Trending worldwide','items':[{'id':1,'media_type':'movie','title':'Synthetic example'}]},
        ]},
      }),200,headers:{'content-type':'application/json'})));
    addTearDown(service.close);
    await tester.runAsync(()=>service.refresh('GLOBAL'));
    offline=true;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:RegionalCatalogPanel(prefs:prefs,client:service))));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic example'),findsOneWidget);
    expect(find.textContaining('unavailable'),findsNothing);
  });
}

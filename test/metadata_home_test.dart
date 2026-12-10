import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/metadata_home.dart';

String response({String region='PH',String mode='live',List<Map<String,dynamic>>? rows})=>jsonEncode({
  'schema':1,'mode':mode,'data':{'region':region,'rows':rows??[
    {'key':'trending','label':'Trending worldwide','items':[
      {'id':101,'media_type':'movie','title':'Synthetic movie'},
      {'id':101,'media_type':'movie','title':'Duplicate'},
      {'id':101,'media_type':'tv','name':'Synthetic TV'},
    ]},
  ]},
});
void main(){
  test('region and media kind remain distinct, duplicates collapse',(){
    final home=MetadataHome.parse(response(),expectedRegion:'PH');
    expect(home.region,'PH');
    expect(home.shelves.single.items.map((t)=>t.kind),['movie','tv']);
  });
  test('rejects stale region and fixture data by default',(){
    expect(()=>MetadataHome.parse(response(region:'JP'),expectedRegion:'PH'),throwsFormatException);
    expect(()=>MetadataHome.parse(response(mode:'fixture'),expectedRegion:'PH'),throwsFormatException);
    expect(MetadataHome.parse(response(mode:'fixture'),expectedRegion:'PH',allowFixture:true).region,'PH');
  });
  test('wrong row kind and regional rows for Global are rejected',(){
    expect(()=>MetadataHome.parse(response(rows:[
      {'key':'popular_tv','label':'Popular TV','items':[{'id':1,'media_type':'movie','title':'Synthetic'}]},
    ]),expectedRegion:'PH'),throwsFormatException);
    expect(()=>MetadataHome.parse(response(region:'GLOBAL',rows:[
      {'key':'regional_movies','label':'Regional movies','items':[]},
    ]),expectedRegion:'GLOBAL'),throwsFormatException);
  });
}

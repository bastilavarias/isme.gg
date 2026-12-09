import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/source_health.dart';

void main(){
  Map<String,dynamic> row(int index,String quality,int seeders,{String support='HARDWARE'})=>
    {'index':index,'downloadKey':'fixture-$index','quality':quality,'seeders':seeders,'codecSupportHint':support};
  test('source health preserves identity and prefers viable sources over unknown hints',(){
    final health=SourceHealth();
    final a=row(0,'1080p',0), b=row(1,'720p',10), c=row(2,'720p',30,support:'LIMITED');
    expect(health.rank([a,b,c]).map((r)=>r['index']),[1,0,2]);
    health.record('fixture-0',successful:true);
    expect(health.rank([a,b,c]).map((r)=>r['index']),[0,1,2]);
    health.record('fixture-0',successful:false);
    expect(health.rank([a,b,c]).map((r)=>r['index']),[1,0,2]);
    expect(health.rank([a,b,c],preserveQuality:true).map((r)=>r['index']),[0,1,2]);
  });
  test('manual group can be filtered before ranking and missing IDs are harmless',(){
    final health=SourceHealth();
    health.record(null,successful:false);
    final a=row(0,'720p',0), b=row(1,'720p',0);
    expect(health.rank([a,b]),[a,b]);
    for(var i=0;i<20;i++)health.record('fixture-0',successful:true);
    expect(health.score(a),40);
  });
}

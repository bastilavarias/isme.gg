import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/player_quality.dart';
import 'package:ismegg/playback_recovery.dart';

const rows=[
  {'index':0,'quality':'720p','name':'Fixture 720p','bytes':100},
  {'index':1,'quality':'1080p','name':'Fixture A 1080p','bytes':200,'downloadKey':'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:3'},
  {'index':2,'quality':'1080p','name':'Fixture B 1080p','bytes':180},
  {'index':3,'quality':'4K','name':'Fixture 4K','bytes':400},
  {'index':4,'quality':'Unknown','name':'Fixture unknown'},
];
void main(){
  test('group by advertised resolution, retain engine rank, omit unknown from simple choices',(){
    expect(qualityOptions(rows).map((q)=>q.quality),['2160p','1080p','720p']);
    expect(qualityOptions(rows).map((q)=>q.index),[3,1,0]);
    expect(sourceQuality({'quality':'1080P'}),'1080p');
    expect(sourceQuality({'quality':'1080p or 720p'}),'Unknown');
    expect(sourceKey(rows,1),'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:3');
    expect(sourceKey(rows,0),isNull);
  });
  test('recovery only considers requested group and respects the existing budget',(){
    final budget=RecoveryBudget()..record(1);
    final candidates=qualityCandidates(rows,'1080p');
    expect(budget.next(current:1,fault:PlaybackFault.transient,candidates:candidates.map((r)=>r['index'] as int),manualSource:false),2);
    expect(budget.nextForStorage(current:1,availableBytes:190,candidates:candidates,manualSource:false),2);
    expect(budget.nextForStorage(current:1,availableBytes:100,candidates:candidates,manualSource:false),isNull);
    budget.record(2);
    expect(budget.next(current:2,fault:PlaybackFault.transient,candidates:candidates.map((r)=>r['index'] as int),manualSource:false),2);
    budget.record(2);
    expect(budget.next(current:2,fault:PlaybackFault.transient,candidates:candidates.map((r)=>r['index'] as int),manualSource:false),isNull);
  });
  test('quality choice resolves immutable key after reorder and rejects missing or changed quality',(){
    const key='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:3';
    const choice=QualityChoice('1080p',1,key:key);
    expect(choice.indexIn(rows),1);
    expect(choice.indexIn([{'index':4,'quality':'1080p','downloadKey':key}]),4);
    expect(choice.indexIn([{'index':1,'quality':'720p','downloadKey':key}]),isNull);
    expect(choice.indexIn([{'index':1,'quality':'1080p'}]),isNull);
    expect(choice.indexIn([rows[1],rows[1]]),isNull);
  });
  testWidgets('quality panel returns grouped or exact choices, not fabricated quality',(tester)async{
    final keyedRows=rows.map((row)=> <String,dynamic>{...row,
      'downloadKey':row['downloadKey']??"${(row['index'] as int).toRadixString(16).padLeft(40,'0')}:0"}).toList();
    QualityChoice? picked;
    await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:Scaffold(body:Builder(builder:(ctx)=>TextButton(
      onPressed:()async{picked=await showPlayerPanel<QualityChoice>(ctx,title:'Quality',child:PlayerQualityMenu(rows:keyedRows,current:0));},
      child:const Text('Open'))))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    expect(find.text('480p'),findsNothing);
    expect(find.text('2160p · 4K'),findsOneWidget);
    await tester.tap(find.text('1080p'));await tester.pumpAndSettle();
    expect(picked?.index,1);expect(picked?.key,'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:3');expect(picked?.quality,'1080p');expect(picked?.exact,false);
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced source selection'));await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Fixture unknown'));
    await tester.tap(find.text('Fixture unknown'));await tester.pumpAndSettle();
    expect(picked?.index,4);expect(picked?.exact,true);
    expect(tester.takeException(),isNull);
  });
  test('sourceBadges parses clean/low-audio tiers, peer speed, file size, and recommended',(){
    final clean=sourceBadges({
      'name':'Avengers.Doomsday.2026.PLSUB.AI.1080p.10bit.DCRip.DD5.1.x265.HEVC-AdL',
      'quality':'1080p','seeders':48,'bytes':1503238554,
    },recommended:true);
    expect(clean.map((b)=>b.label),['Recommended','Clean 1080p','Fast · 48 peers','1.4 GB']);
    expect(clean[0].tone,SourceBadgeTone.accent);
    expect(clean[1].tone,SourceBadgeTone.positive);

    final cam=sourceBadges({
      'name':'Avengers.Doomsday.2026.HDTC.LiNE.720p',
      'quality':'720p','seeders':3,'bytes':734003200,
    });
    expect(cam.map((b)=>b.label),['Cam / Low Audio','Slow · 3 peers','700 MB']);
    expect(cam[0].tone,SourceBadgeTone.warning);
    expect(cam[1].tone,SourceBadgeTone.warning);

    final fourK=sourceBadges({'name':'Movie.2026.2160p.WEB-DL.mkv','quality':'2160p','seeders':0,'bytes':0});
    expect(fourK.map((b)=>b.label),['Clean 4K']);
    expect(formatSourceBytes(null),isNull);
    expect(formatSourceBytes(0),isNull);
  });
  testWidgets('advanced source list renders human-readable source badges',(tester)async{
    final badgeRows=[
      {
        'index':0,'quality':'1080p','seeders':60,'bytes':1503238554,
        'name':'Avengers.Doomsday.2026.PLSUB.AI.1080p.10bit.DCRip.HEVC-AdL',
        'downloadKey':'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:0',
      },
      {
        'index':1,'quality':'720p','seeders':2,'bytes':629145600,
        'name':'Avengers.Doomsday.2026.HDTC.LiNE.720p',
        'downloadKey':'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:0',
      },
    ];
    await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:Scaffold(body:Builder(builder:(ctx)=>TextButton(
      onPressed:()=>showPlayerPanel<QualityChoice>(ctx,title:'Quality',child:PlayerQualityMenu(rows:badgeRows,current:0)),
      child:const Text('Open'))))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced source selection'));await tester.pumpAndSettle();
    expect(find.text('Recommended'),findsOneWidget);
    expect(find.text('Clean 1080p'),findsOneWidget);
    expect(find.text('Fast · 60 peers'),findsOneWidget);
    expect(find.text('1.4 GB'),findsOneWidget);
    expect(find.text('Cam / Low Audio'),findsOneWidget);
    expect(find.text('Slow · 2 peers'),findsOneWidget);
    expect(find.text('600 MB'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}

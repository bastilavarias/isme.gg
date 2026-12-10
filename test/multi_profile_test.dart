import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/catalog_region.dart';
import 'package:ismegg/local_profile.dart';
import 'package:ismegg/profile_selector.dart';
import 'package:ismegg/profile_store.dart';
import 'package:ismegg/home_sections.dart';
import 'package:ismegg/system_notice.dart';

void main(){
  test('clean initialization is one-time; profile reset and cooldown are isolated',()async{
    SharedPreferences.setMockInitialValues({'watch-v1':'legacy','bookmarks-v1':'legacy','isme-mobile-searches':<String>['old']});
    final prefs=await SharedPreferences.getInstance(),store=ProfileStore(await SharedPreferences.getInstance());
    await store.initialize();
    expect(prefs.containsKey('watch-v1'),isFalse);
    final a=await store.create('A','isme','PH'),b=await store.create('B','latte','JP');
    final pa=ProfilePreferences(store,a.id),pb=ProfilePreferences(store,b.id);
    await pa.setStringList('isme-mobile-searches',['one']);
    await pb.setStringList('isme-mobile-searches',['two']);
    await pa.setString('isme-metadata-home-v2:test:PH','a');
    await pb.setString('isme-metadata-home-v2:test:JP','b');
    await store.initialize();
    expect(store.profiles.length,2);
    expect(LocalProfile.read(pa)!.id,a.id);
    expect(LocalProfile.read(pb)!.id,b.id);
    final now=DateTime.utc(2026,12,11);
    await pa.markRecovery(now);await pb.markRecovery(now.add(const Duration(days:1)));
    expect(pa.recoveryDue(now.add(const Duration(hours:71,minutes:59))),isFalse);
    expect(pa.recoveryDue(now.add(const Duration(days:3))),isTrue);
    expect(pb.recoveryDue(now.add(const Duration(days:3))),isFalse);
    await pa.clearTemporary();
    expect(pa.getString('isme-metadata-home-v2:test:PH'),isNull);
    expect(pa.getStringList('isme-mobile-searches'),['one']);
    expect(pb.getString('isme-metadata-home-v2:test:JP'),'b');
    await pa.clearPersonal();
    expect(pa.getStringList('isme-mobile-searches'),isNull);
    expect(pb.getStringList('isme-mobile-searches'),['two']);
    expect(CatalogRegion.current(pa),'PH');
    expect(CatalogRegion.current(pb),'JP');
    expect(pa.recoveryDue(now.add(const Duration(days:3))),isTrue);
    expect(store.profiles.length,2);
    await store.delete(a.id);
    expect(store.profiles.single.id,b.id);
    await expectLater(store.delete(b.id),throwsStateError);
  });
  test('Home editorial rows match region while weekly rows remain global',(){
    expect(homeSections(weeklySectionKeys,region:'GLOBAL').keys,['weekly_movies','weekly_tv','recent_home']);
    expect(homeSections(weeklySectionKeys,region:'PH').containsKey('pinoy_home'),isTrue);
    expect(homeSections(weeklySectionKeys,region:'KR').containsKey('korean_home'),isTrue);
    expect(homeSections(weeklySectionKeys,region:'JP').containsKey('anime'),isTrue);
    expect(homeSections(weeklySectionKeys,region:'BR').containsKey('pinoy_home'),isFalse);
  });
  testWidgets('startup requires profile selection even when one profile exists',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance(),store=ProfileStore(await SharedPreferences.getInstance());
    await store.initialize();
    await store.create('Viewer','isme','GLOBAL');
    var opened=0,closed=0;
    Widget app()=>MaterialApp(home:ProfileSelector(prefs:prefs,tv:false,deleteData:(_)async{},open:(profile)async{
      opened++;
      return ProfileSession(reset:()async{},close:()async{closed++;},child:Scaffold(body:TextButton(
        onPressed:profile.onSwitch,child:const Text('Switch profile'))));
    }));
    await tester.pumpWidget(app());await tester.pumpAndSettle();
    expect(find.text("Who's watching?"),findsOneWidget);
    expect(opened,0);
    await tester.tap(find.text('Viewer'));await tester.pumpAndSettle();
    expect(find.text('Switch profile'),findsOneWidget);expect(opened,1);
    await tester.tap(find.text('Switch profile'));await tester.pumpAndSettle();
    expect(find.text("Who's watching?"),findsOneWidget);expect(closed,1);
  });
  testWidgets('notice hides with text button and persists on remount',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    Widget app()=>MaterialApp(home:Scaffold(body:SystemNotice(prefs:prefs,fetchRemote:false,onReport:(){})));
    await tester.pumpWidget(app());await tester.pumpAndSettle();
    expect(find.text('Report seller'),findsOneWidget);
    await tester.tap(find.text('Hide'));await tester.pumpAndSettle();
    expect(find.text(SystemNotice.warning),findsNothing);
    expect(SystemNotice.visible(prefs),isFalse);
    await tester.pumpWidget(const SizedBox());await tester.pumpWidget(app());await tester.pumpAndSettle();
    expect(find.text('Report seller'),findsNothing);
  });
}

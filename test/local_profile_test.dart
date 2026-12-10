import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:ismegg/dicebear_avatar_assets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/local_profile.dart';
import 'package:ismegg/catalog_region.dart';
import 'package:ismegg/profile_setup.dart';
import 'package:ismegg/tv_keyboard.dart';

void main(){
  test('all avatar IDs map to small offline DiceBear PNGs',(){
    expect(LocalProfile.avatars.keys.toSet(),diceBearAvatarPng.keys.toSet());
    expect(LocalProfile.avatarGroups.values.expand((ids)=>ids).toSet(),LocalProfile.avatars.keys.toSet());
    expect(diceBearAvatarPng.length,12);
    for(final encoded in diceBearAvatarPng.values){
      final bytes=base64Decode(encoded);
      expect(bytes.take(8),[137,80,78,71,13,10,26,10]);
      final header=ByteData.sublistView(bytes);
      expect(header.getUint32(16),96);
      expect(header.getUint32(20),96);
      expect(bytes.length,lessThan(30000));
    }
  });
  test('profile persists, edits preserve ID and library, setup pending is cleared',()async{
    SharedPreferences.setMockInitialValues({'bookmarks-v1':'retained','isme-provider-country':'PH'});
    final prefs=await SharedPreferences.getInstance();
    expect(LocalProfile.hasLegacyPrefs(prefs),isTrue);
    await LocalProfile.markPending(prefs);
    expect(LocalProfile.pending(prefs),isTrue);
    final first=await LocalProfile.save(prefs,name:'  ',avatar:'isme',region:'JP');
    expect(first.name,'Guest');
    expect(LocalProfile.pending(prefs),isFalse);
    final updated=await LocalProfile.save(prefs,name:'  Sebastian  ',avatar:'latte',region:'GLOBAL');
    expect(updated.id,first.id);
    expect(LocalProfile.read(prefs)!.name,'Sebastian');
    expect(LocalProfile.read(prefs)!.avatar,'latte');
    expect(CatalogRegion.current(prefs),'GLOBAL');
    expect(prefs.getString('bookmarks-v1'),'retained');
    expect(prefs.getString('isme-provider-country'),'PH');
    expect(LocalProfile.cleanName('x'*30).length,24);
    await expectLater(LocalProfile.save(prefs,name:'Guest',avatar:'bad',region:'GLOBAL'),throwsArgumentError);
  });

  testWidgets('fresh mobile user can skip offline and return directly to Home',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    Widget app()=>MaterialApp(home:ProfileGate(prefs:prefs,tv:false,existingInstall:false,
      child:const Scaffold(body:Text('Home ready'))));
    await tester.pumpWidget(app());
    expect(find.text('Welcome to isme.gg'),findsOneWidget);
    await tester.tap(find.text('Skip setup'));
    await tester.pumpAndSettle();
    expect(find.text('Home ready'),findsOneWidget);
    expect(LocalProfile.read(prefs)!.name,'Guest');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    expect(find.text('Home ready'),findsOneWidget);
  });

  testWidgets('upgrade does not force onboarding',(tester)async{
    SharedPreferences.setMockInitialValues({'isme-whats-new-acknowledged-code':40});
    final prefs=await SharedPreferences.getInstance();
    await tester.pumpWidget(MaterialApp(home:ProfileGate(prefs:prefs,tv:false,existingInstall:true,
      child:const Scaffold(body:Text('Home ready')))));
    expect(find.text('Home ready'),findsOneWidget);
    expect(find.text('Welcome to isme.gg'),findsNothing);
  });

  testWidgets('TV uses shared Search grid, cancel does not save, confirm restores name',(tester)async{
    SharedPreferences.setMockInitialValues({});
    final prefs=await SharedPreferences.getInstance();
    await tester.pumpWidget(MaterialApp(home:ProfileSetup(prefs:prefs,tv:true,onSaved:(){})));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter your name (optional)'));
    await tester.pumpAndSettle();
    expect(find.byType(TvKeyboardGrid),findsOneWidget);
    expect(find.byType(TextField),findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('A'),findsWidgets);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your name (optional)'),findsOneWidget);
    await tester.tap(find.text('Enter your name (optional)'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('AB'),findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('profile-key-37')));
    await tester.tap(find.byKey(const ValueKey('profile-key-37')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('A'),findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('avatar-latte')));
    await tester.tap(find.byKey(const ValueKey('avatar-latte')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start watching'));
    await tester.tap(find.text('Start watching'));
    await tester.pumpAndSettle();
    expect(LocalProfile.read(prefs)!.name,'A');
    expect(LocalProfile.read(prefs)!.avatar,'latte');
  });
}

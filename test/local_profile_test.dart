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
import 'package:ismegg/wordmark.dart';
import 'package:ismegg/design.dart';

void main(){
  test('all avatar IDs map to small offline DiceBear PNGs',(){
    expect(LocalProfile.avatars.keys.toSet(),diceBearAvatarPng.keys.toSet());
    expect(LocalProfile.avatarGroups.values.expand((ids)=>ids).toSet(),LocalProfile.avatars.keys.toSet());
    expect(diceBearAvatarPng.length,12);
    expect(LocalProfile.avatars['milo'],'Blythe');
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

  for(final size in [const Size(960,540),const Size(1280,720),const Size(1920,1080)]){
    for(final editing in [false,true]){
      testWidgets('TV profile actions visible at $size editing=$editing',(tester)async{
        SharedPreferences.setMockInitialValues({});
        final prefs=await SharedPreferences.getInstance();
        tester.view.physicalSize=size;
        tester.view.devicePixelRatio=1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        String? chosen;
        await tester.pumpWidget(MaterialApp(theme:cinemaTheme(),home:ProfileSetup(
          prefs:prefs,tv:true,editing:editing,canCancel:editing,onSaved:(){},
          saveProfile:(name,avatar,region)async{chosen=avatar;})));
        await tester.pumpAndSettle();
        if(!editing){
          await tester.tap(find.text('Continue'));
          await tester.pumpAndSettle();
        }
        final primary=find.byKey(const ValueKey('profile-primary'));
        expect(primary.hitTestable(),findsOneWidget);
        expect(find.text(editing?'Cancel':'Skip setup').hitTestable(),findsOneWidget);
        if(!editing)expect(find.text('Back').hitTestable(),findsOneWidget);
        expect(find.byKey(const ValueKey('avatar-milo')).hitTestable(),findsOneWidget);
        final nameButton=find.text('Enter your name (optional)');
        final avatarHeading=find.text('Choose an avatar');
        expect(tester.getTopLeft(avatarHeading).dx,greaterThan(tester.getTopLeft(nameButton).dx));
        await tester.tap(find.byKey(const ValueKey('avatar-milo')));
        await tester.pumpAndSettle();
        await tester.tap(primary);
        await tester.pumpAndSettle();
        expect(chosen,'milo');
        expect(tester.takeException(),isNull);
      });
    }
  }
  testWidgets('shared wordmark shows the complete orange suffix',(tester)async{
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Wordmark())));
    final text=tester.widget<Text>(find.descendant(of:find.byType(Wordmark),matching:find.byType(Text)));
    final span=text.textSpan! as TextSpan;
    expect(span.toPlainText(),'isme.gg');
    expect((span.children!.last as TextSpan).text,'.gg');
    expect((span.children!.last as TextSpan).style!.color,const Color(0xFFFF8617));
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

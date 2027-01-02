import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:ismegg/back_navigation.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/whats_new/whats_new_controller.dart';

void main(){
  test('only registered, unacknowledged builds are eligible',()async{
    SharedPreferences.setMockInitialValues({});
    final p=await SharedPreferences.getInstance();
    expect(WhatsNewController.pending(p,'0.2.0',17),isTrue);
    expect(WhatsNewController.pending(p,'0.1.0',16),isFalse);
    expect(WhatsNewController.pending(p,'0.2.0',18),isFalse);
    expect(WhatsNewController.pending(p,'2.0.1',18),isTrue);
    await p.setInt(WhatsNewController.acknowledgedKey,17);
    expect(WhatsNewController.pending(p,'0.2.0',17),isFalse);
    expect(WhatsNewController.pending(p,'2.0.1',18),isTrue);
  });

  Future<SharedPreferences> open(WidgetTester tester,{bool upgraded=true,bool preview=false,
    Size size=const Size(412,915),Map<String,Object> saved=const {},
    String version='2.0.1',int code=18})async{
    SharedPreferences.setMockInitialValues(saved);
    final p=await SharedPreferences.getInstance();
    tester.view.physicalSize=size;
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:cinemaTheme(),home:Scaffold(
      body:Builder(builder:(ctx)=>TextButton(
        onPressed:()=>WhatsNewController.show(ctx,p,version:version,code:code,upgraded:upgraded,preview:preview),
        child:const Text('Open release'))))));
    await tester.tap(find.text('Open release'));
    await tester.pumpAndSettle();
    return p;
  }
  Future<void> confirm(WidgetTester t)async{
    await t.tap(find.text('Continue'));await t.pumpAndSettle();
  }


  for(final size in [const Size(390,844),const Size(960,540)]){
    testWidgets('v0.6.0 global release notice and acknowledgement at $size',(t)async{
      final p=await open(t,version:'0.6.0',code:41,size:size,saved:{
        WhatsNewController.acknowledgedKey:40,AppPreferences.nativeDirectKey:false,
      });
      expect(find.text('Your cinema. Your world.'),findsOneWidget);
      expect(find.text('Important upgrade notice'),findsOneWidget);
      final button=find.text('Continue to isme.gg');
      expect(button.hitTestable(),findsOneWidget);
      if(size.width>600){await t.sendKeyEvent(LogicalKeyboardKey.select);}
      else{await t.tap(button);}
      await t.pumpAndSettle();
      expect(p.getInt(WhatsNewController.acknowledgedKey),41);
      expect(AppPreferences.nativeDirect(p),isFalse);
      expect(find.byType(AlertDialog),findsNothing);
      await t.tap(find.text('Open release'));await t.pumpAndSettle();
      expect(find.byType(AlertDialog),findsNothing);
    });
  }

  testWidgets('update is informational and acknowledged once',(t)async{
    final p=await open(t);
    expect(find.text("You're up to date!"),findsOneWidget);
    expect(find.text('🎉'),findsOneWidget);
    expect(find.text('Successfully updated to v2.0.1'),findsOneWidget);
    expect(find.byType(CheckboxListTile),findsNothing);
    expect(find.text('Native Direct: On  •  Fast Startup: On'),findsOneWidget);
    await confirm(t);
    expect(AppPreferences.nativeDirect(p),isTrue);
    expect(AppPreferences.fastStartup(p),isTrue);
    expect(AppPreferences.adaptiveBuffering(p),isTrue);
    expect(p.containsKey(AppPreferences.nativeDirectKey),isFalse);
    expect(p.getInt(WhatsNewController.acknowledgedKey),18);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.text("You're up to date!"),findsNothing);
  });
  testWidgets('welcome preserves explicit legacy and fast startup choices',(t)async{
    final p=await open(t,upgraded:false,saved:{
      AppPreferences.nativeDirectKey:false,AppPreferences.fastStartupKey:false,
      AppPreferences.adaptiveBufferingKey:false,
    });
    expect(find.text('Welcome to isme.gg'),findsOneWidget);
    expect(find.text('Native Direct: Off  •  Fast Startup: Off'),findsOneWidget);
    await confirm(t);
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.fastStartup(p),isFalse);
    expect(AppPreferences.adaptiveBuffering(p),isFalse);
    expect(p.getInt(WhatsNewController.acknowledgedKey),18);
  });
  testWidgets('TV remote select activates focused Continue',(t)async{
    final p=await open(t,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),18);
  });
  testWidgets('TV Back acknowledges and closes only the modal',(t)async{
    final p=await open(t,size:const Size(960,540));
    // The application gate uses a real monotonic clock, independent of fake
    // frame time in widget tests. Allow the prior test's dismissal to expire.
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.goBack,physicalKey:PhysicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(find.text('Open release'),findsOneWidget);
    expect(p.getInt(WhatsNewController.acknowledgedKey),18);
  });
  testWidgets('v2.1.0 mobile modal acknowledges once and preserves playback settings',(t)async{
    final p=await open(t,version:'2.1.0',code:19,saved:{
      WhatsNewController.acknowledgedKey:18,AppPreferences.nativeDirectKey:false,
      AppPreferences.fastStartupKey:false,
    });
    expect(find.text('Meet Isme! 🐾'),findsOneWidget);
    expect(find.text('ISME.GG · VERSION 2.1.0'),findsOneWidget);
    expect(find.text('Cleaner platform icons'),findsOneWidget);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Enjoy the show!'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),19);
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v2.1.0 TV select acknowledges and debug preview does not persist',(t)async{
    final p=await open(t,version:'2.1.0',code:19,preview:true,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.containsKey(WhatsNewController.acknowledgedKey),isFalse);
  });
  testWidgets('v2.1.1 mobile modal preserves settings and acknowledges only once',(t)async{
    final p=await open(t,version:'2.1.1',code:20,saved:{
      WhatsNewController.acknowledgedKey:19,AppPreferences.awakeKey:false,
    });
    expect(find.text('Uninterrupted entertainment.'),findsOneWidget);
    expect(find.text("WHAT'S NEW · v2.1.1"),findsOneWidget);
    expect(find.text("We've improved screen-awake protection to prevent your TV from dimming or entering screensaver mode during playback."),findsOneWidget);
    expect(find.text('Sit back, relax, and enjoy your movie.'),findsOneWidget);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),20);
    expect(AppPreferences.awake(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v2.1.1 TV remote select acknowledges focused modal',(t)async{
    final p=await open(t,version:'2.1.1',code:20,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),20);
  });
  testWidgets('v0.2.1 mobile acknowledges upgrade from misnumbered build',(t)async{
    final p=await open(t,version:'0.2.1',code:21,saved:{
      WhatsNewController.acknowledgedKey:20,AppPreferences.nativeDirectKey:false,
      AppPreferences.fastStartupKey:false,
    });
    expect(find.text("What's new in 0.2.1"),findsOneWidget);
    expect(find.text('Improved subtitle switching'),findsOneWidget);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Continue watching'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),21);
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.2.1 TV remote select acknowledges focused modal',(t)async{
    final p=await open(t,version:'0.2.1',code:21,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),21);
  });
  testWidgets('v0.3.0 approved modal preserves mobile preferences and acknowledges once',(t)async{
    final p=await open(t,version:'0.3.0',code:22,saved:{
      WhatsNewController.acknowledgedKey:21,AppPreferences.nativeDirectKey:false,
      AppPreferences.fastStartupKey:false,
    });
    expect(find.text('A bigger cinema experience.'),findsOneWidget);
    expect(find.text("WHAT'S NEW · v0.3.0"),findsOneWidget);
    expect(find.text('isme.gg is now available on Windows!'),findsOneWidget);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Continue watching'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),22);
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.3.0 TV select acknowledges focused modal',(t)async{
    final p=await open(t,version:'0.3.0',code:22,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),22);
  });
  testWidgets('v0.3.1 mobile modal preserves all explicit playback preferences',(t)async{
    final p=await open(t,version:'0.3.1',code:23,saved:{
      WhatsNewController.acknowledgedKey:22,AppPreferences.decoderKey:'compatibility',
      AppPreferences.nativeDirectKey:false,AppPreferences.fastStartupKey:false,
      AppPreferences.adaptiveBufferingKey:false,
    });
    expect(find.text('Faster starts. More movie time.'),findsOneWidget);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Awesome!'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),23);
    expect(AppPreferences.decoder(p),'compatibility');
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.fastStartup(p),isFalse);
    expect(AppPreferences.adaptiveBuffering(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.3.1 TV remote select acknowledges focused modal',(t)async{
    final p=await open(t,version:'0.3.1',code:23,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),23);
    expect(AppPreferences.decoder(p),'cinema');
  });
  testWidgets('v0.3.2 mobile shows approved content and acknowledges without changing preferences',(t)async{
    final p=await open(t,version:'0.3.2',code:24,saved:{
      WhatsNewController.acknowledgedKey:23,AppPreferences.decoderKey:'compatibility',
      AppPreferences.nativeDirectKey:false,AppPreferences.fastStartupKey:false,
    });
    for(final text in ["Know what you're watching.","WHAT'S NEW · v0.3.2",
      'More visibility. Less guesswork.','Active subtitles','Playback source details','Better desktop discovery']){
      expect(find.text(text),findsOneWidget);
    }
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Awesome!'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),24);
    expect(AppPreferences.decoder(p),'compatibility');
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.3.2 TV remote acknowledges approved modal',(t)async{
    final p=await open(t,version:'0.3.2',code:24,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),24);
  });
  testWidgets('v0.4.0 approved mobile modal acknowledges once and preserves settings',(t)async{
    final p=await open(t,version:'0.4.0',code:25,saved:{
      WhatsNewController.acknowledgedKey:24,AppPreferences.nativeDirectKey:false,
      AppPreferences.fastStartupKey:false,AppPreferences.adaptiveBufferingKey:false,
    });
    for(final label in ["What's new in v0.4.0",'Your movie nights just got better.',
      'Watch offline','Smarter mobile playback','More reliable playback','Stability improvements']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text("Let's watch!"));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),25);
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.fastStartup(p),isFalse);
    expect(AppPreferences.adaptiveBuffering(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.0 TV remote acknowledges the focused modal',(t)async{
    final p=await open(t,version:'0.4.0',code:25,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),25);
  });
  testWidgets('v0.4.1 approved mobile modal acknowledges once and preserves settings',(t)async{
    final p=await open(t,version:'0.4.1',code:26,saved:{
      WhatsNewController.acknowledgedKey:25,AppPreferences.nativeDirectKey:false,
      AppPreferences.fastStartupKey:false,AppPreferences.adaptiveBufferingKey:false,
    });
    for(final label in ["What's new in v0.4.1",'Simpler downloads','Cleaner download confirmation.',
      'More room for movies','Download beyond the previous 20 GiB library limit, subject to available device storage.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text("Let's watch!"));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),26);
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.fastStartup(p),isFalse);
    expect(AppPreferences.adaptiveBuffering(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.1 TV remote acknowledges the focused modal',(t)async{
    final p=await open(t,version:'0.4.1',code:26,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),26);
  });
  testWidgets('v0.4.2 approved mobile modal acknowledges once and preserves settings',(t)async{
    final p=await open(t,version:'0.4.2',code:27,saved:{
      WhatsNewController.acknowledgedKey:26,AppPreferences.nativeDirectKey:false,
      AppPreferences.fastStartupKey:false,AppPreferences.adaptiveBufferingKey:false,
    });
    for(final label in ["What's new in v0.4.2",'Know before you watch','See whether a source has been found before pressing Play.',
      'Lightweight availability checks','Quick, unobtrusive checks without interrupting your browsing experience.',
      'Coming soon',"Know when upcoming episodes haven't aired yet."]){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text("Let's watch!"));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),27);
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.fastStartup(p),isFalse);
    expect(AppPreferences.adaptiveBuffering(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.2 TV remote acknowledges the focused modal',(t)async{
    final p=await open(t,version:'0.4.2',code:27,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),27);
  });
  testWidgets('v0.4.3 mobile shows loading changes and preserves preferences',(t)async{
    final p=await open(t,version:'0.4.3',code:28,saved:{
      WhatsNewController.acknowledgedKey:27,AppPreferences.fastStartupKey:false,
    });
    for(final label in ["What's New",'v0.4.3','Improved playback recovery',
      'More accurate availability','Better loading experience',
      'Clearer feedback when playback takes longer than usual.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Continue watching'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),28);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.3 TV remote acknowledges the focused modal',(t)async{
    final p=await open(t,version:'0.4.3',code:28,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),28);
  });
  testWidgets('v0.4.4 mobile shows approved modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.4.4',code:29,saved:{
      WhatsNewController.acknowledgedKey:28,AppPreferences.fastStartupKey:false,
    });
    for(final label in ['A smoother loading experience',"What's new in v0.4.4",
      'New loading bar','Visible feedback while your video is preparing.',
      'Consistent across devices','Android Mobile, Android TV and Windows.',
      'Better waiting experience','Clear feedback when playback takes longer.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Continue watching'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),29);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.4 TV remote acknowledges focused modal',(t)async{
    final p=await open(t,version:'0.4.4',code:29,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),29);
  });
  testWidgets('v0.4.5 mobile shows approved presence modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.4.5',code:30,saved:{
      WhatsNewController.acknowledgedKey:29,AppPreferences.fastStartupKey:false,
    });
    for(final label in ["You're not watching alone.","What's new in v0.4.5",
      '3 Online','Example live online indicator','Live online counter',
      'See how many people are using isme.gg right now.','Privacy first',
      'No accounts, device identifiers or watch history collected.',
      'Lightweight by design','No interruptions to your streaming experience.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Continue watching'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),30);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.5 TV remote acknowledges focused presence modal',(t)async{
    final p=await open(t,version:'0.4.5',code:30,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),30);
  });
  testWidgets('v0.4.6 mobile presents approved features and acknowledges once',(t)async{
    final p=await open(t,version:'0.4.6',code:31,saved:{
      WhatsNewController.acknowledgedKey:30,AppPreferences.fastStartupKey:false,
    });
    for(final label in ["What's New",'Download more. Watch anywhere.','v0.4.6',
      'Bulk episode downloads','Download multiple episodes with a single action.',
      'Background downloads','Keep downloading while using other apps.',
      'Preferred audio language','Automatically select your preferred audio when available.',
      'Performance recovery','Easily clear temporary caches when isme.gg feels slow.',
      'Downloads are available on mobile and Windows only.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),31);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.6 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.4.6',code:31,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),31);
  });
  testWidgets('v0.4.7 mobile presents approved download hotfix and acknowledges once',(t)async{
    final p=await open(t,version:'0.4.7',code:32,saved:{
      WhatsNewController.acknowledgedKey:31,AppPreferences.fastStartupKey:false,
    });
    for(final label in ["What's New",'More reliable downloads.','v0.4.7',
      'Background download improvements','Independent download worker designed to continue even when you close the app.',
      'Automatic retries','Recover from temporary transfer interruptions.',
      'Download recovery','Preserve verified download progress when interrupted.',
      'Improved progress indicators','Clearer download progress using our signature orange.',
      'Downloads remain exclusive to mobile and Windows.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),32);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.7 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.4.7',code:32,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),32);
  });
  testWidgets('v0.4.8 mobile presents approved source selection and acknowledges once',(t)async{
    final p=await open(t,version:'0.4.8',code:33,saved:{
      WhatsNewController.acknowledgedKey:32,AppPreferences.fastStartupKey:false,
    });
    for(final label in ["What's New",'Your downloads. Your choice.','v0.4.8',
      'Manual source selection','Choose exactly which source you want to download.',
      'Automatic downloads','Let isme.gg select a source for you.',
      'Flexible bulk downloads','Select different sources for individual episodes.',
      'Persistent source selection','Resume downloads without switching your selected source.',
      'Available on mobile and Windows.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),33);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.8 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.4.8',code:33,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),33);
  });
  testWidgets('v0.4.9 mobile presents approved shared storage modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.4.9',code:34,saved:{
      WhatsNewController.acknowledgedKey:33,AppPreferences.fastStartupKey:false,
    });
    for(final label in ["What's New",'Your downloads, anywhere.','v0.4.9',
      'Save to gallery','Completed videos are saved to shared storage.',
      'Open with your favorite player','Use compatible external video players on Android.',
      'Easy file access','Access completed downloads outside isme.gg.',
      'Existing download migration','Keep your previously downloaded videos without downloading again.',
      'Shared storage is supported on Android 10+ and Windows.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),34);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.9 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.4.9',code:34,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),34);
  });
  testWidgets('v0.4.10 mobile presents approved gallery hotfix and acknowledges once',(t)async{
    final p=await open(t,version:'0.4.10',code:35,saved:{
      WhatsNewController.acknowledgedKey:34,AppPreferences.fastStartupKey:false,
    });
    for(final label in ["What's New",'Gallery export improvements.','v0.4.10',
      'Improved gallery export','Improved compatibility with Android shared storage.',
      'Safe download recovery','Existing downloads are preserved when saving fails.',
      'Better error messages','See why a video could not be saved.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),35);
    expect(AppPreferences.fastStartup(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.4.10 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.4.10',code:35,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),35);
  });
  testWidgets('v0.5.0 mobile presents approved player overhaul and acknowledges once',(t)async{
    final p=await open(t,version:'0.5.0',code:36,saved:{
      WhatsNewController.acknowledgedKey:35,AppPreferences.fastStartupKey:false,
      AppPreferences.nativeDirectKey:false,AppPreferences.decoderKey:'compatibility',
    });
    for(final label in ["What's New",'A better way to watch.','v0.5.0',
      'Redesigned player settings','Quality, audio, subtitles and playback controls in one place.',
      'Easy quality switching','Choose your resolution without browsing individual sources.',
      'Smarter playback engine','Improved codec compatibility and decoder recovery.',
      'Better loading experience','See when your video is preparing or buffering.',
      'More playback controls','Adjust playback speed, volume and picture size.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),36);
    expect(AppPreferences.fastStartup(p),isFalse);
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.decoder(p),'compatibility');
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.5.0 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.5.0',code:36,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),36);
  });
  testWidgets('v0.5.1 mobile presents approved loading hotfix and acknowledges once',(t)async{
    final p=await open(t,version:'0.5.1',code:37,saved:{
      WhatsNewController.acknowledgedKey:36,AppPreferences.fastStartupKey:false,
      AppPreferences.nativeDirectKey:false,AppPreferences.decoderKey:'compatibility',
    });
    for(final label in ["What's New",'A smoother playback experience.','v0.5.1',
      'Improved player loading','Loading indicators remain visible until playback starts.',
      'Better buffering detection','Clearer feedback when playback temporarily stalls.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),37);
    expect(AppPreferences.fastStartup(p),isFalse);
    expect(AppPreferences.nativeDirect(p),isFalse);
    expect(AppPreferences.decoder(p),'compatibility');
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.5.1 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.5.1',code:37,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),37);
  });
  testWidgets('v0.5.2 mobile presents approved multitasking modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.5.2',code:38,saved:{
      WhatsNewController.acknowledgedKey:37,AppPreferences.pictureInPictureKey:false,
    });
    for(final label in ["What's New",'Keep watching, keep multitasking.','v0.5.2',
      'Background playback','Continue listening while using other apps.',
      'Automatic fullscreen','Movies and episodes automatically open in fullscreen.',
      'Picture-in-Picture','Enable floating video playback in Settings.',
      'Media controls','Control playback from notifications and the lock screen.']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),38);
    expect(AppPreferences.pictureInPicture(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.5.2 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.5.2',code:38,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),38);
  });
  testWidgets('v0.5.3 mobile shows approved playback modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.5.3',code:39,saved:{
      WhatsNewController.acknowledgedKey:38,AppPreferences.pictureInPictureKey:false,
    });
    for(final label in ["WHAT'S NEW · v0.5.3",'A better playback experience.',
      'Improved playback startup','More efficient media preparation.',
      'More reliable streaming','Improved buffering and automatic recovery.',
      'Better subtitles','Improved subtitle selection and readability.',
      'Simplified settings','Fewer experimental options. Just press play.','Continue watching']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Continue watching'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),39);
    expect(AppPreferences.pictureInPicture(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.5.3 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.5.3',code:39,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),39);
  });
  testWidgets('v0.5.4 mobile shows approved anti-resale modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.5.4',code:40,saved:{
      WhatsNewController.acknowledgedKey:39,AppPreferences.pictureInPictureKey:false,
    });
    for(final label in ['🐕','Always free. Never for sale.','isme.gg v0.5.4',
      "Movie nights shouldn't come with a price tag.",
      '100% free','No subscriptions, activation fees or premium access.',
      'Always up to date','Required updates keep everyone on the latest version.',
      'System announcements','Important information directly inside the app.','Continue watching']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.tap(find.text('Continue watching'));await t.pumpAndSettle();
    expect(p.getInt(WhatsNewController.acknowledgedKey),40);
    expect(AppPreferences.pictureInPicture(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.5.4 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.5.4',code:40,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),40);
  });
  testWidgets('v0.6.2 mobile shows approved subtitle modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.6.2',code:43,saved:{
      WhatsNewController.acknowledgedKey:42,AppPreferences.pictureInPictureKey:false,
    });
    for(final label in ["What's New",'Cleaner, more accurate subtitles.','v0.6.2',
      'Subtitle sync','Adjust subtitle timing (-1.0s to +1.0s steps, up to ±30s) live during playback.',
      'Smarter subtitle selection','Keeps synced embedded subtitles on resumed videos, remembers your per-title choice and sync offset, and filters mismatched episodes/seasons.',
      'Refined subtitle menu','Redesigned landscape side panel so you can adjust captions without leaving the video.','Continue']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),43);
    expect(AppPreferences.pictureInPicture(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.6.2 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.6.2',code:43,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),43);
  });
  testWidgets('v0.6.3 mobile shows approved layout fix modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.6.3',code:44,saved:{
      WhatsNewController.acknowledgedKey:43,AppPreferences.pictureInPictureKey:false,
    });
    for(final label in ["What's New",'Cleaner series pages on mobile.','v0.6.3',
      'Long season name layout fix',
      'Keeps the Episodes heading on a single line and truncates long season titles cleanly on mobile series pages.',
      'Continue']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),44);
    expect(AppPreferences.pictureInPicture(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.6.3 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.6.3',code:44,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),44);
  });
  testWidgets('v0.6.4 mobile shows approved Doomsday source modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.6.4',code:45,saved:{
      WhatsNewController.acknowledgedKey:44,AppPreferences.pictureInPictureKey:false,
    });
    for(final label in ["What's New",'Clearer default playback for Avengers: Doomsday.','v0.6.4',
      'Automatic clear source for Avengers: Doomsday',
      'Automatically selects the clearer 1080p copy when available, with automatic fallback if unavailable.',
      'Continue']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),45);
    expect(AppPreferences.pictureInPicture(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.6.4 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.6.4',code:45,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),45);
  });
  testWidgets('v0.7.0 mobile shows approved modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.7.0',code:46,saved:{
      WhatsNewController.acknowledgedKey:45,AppPreferences.pictureInPictureKey:false,
    });
    for(final label in ["What's New",'Smarter source selection, faster switching, and binge upgrades.','v0.7.0',
      'Live source rules & merged providers',
      'Source badges & one-tap switching',
      'Skip Intro & faster next episodes',
      'Account-free LAN QR sync',
      'Continue']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),46);
    expect(AppPreferences.pictureInPicture(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.7.0 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.7.0',code:46,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),46);
  });
  testWidgets('v0.7.1 mobile shows approved modal and acknowledges once',(t)async{
    final p=await open(t,version:'0.7.1',code:47,saved:{
      WhatsNewController.acknowledgedKey:46,AppPreferences.pictureInPictureKey:false,
    });
    for(final label in ["What's New",'Community-powered bad-source auto-demotion.','v0.7.1',
      'Crowd-reported bad-source auto-demotion',
      'Tapping Switch source now sends an anonymous report so broken or low-quality copies are automatically demoted for everyone.',
      'Continue']){
      expect(find.text(label),findsOneWidget);
    }
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await confirm(t);
    expect(p.getInt(WhatsNewController.acknowledgedKey),47);
    expect(AppPreferences.pictureInPicture(p),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
  });
  testWidgets('v0.7.1 TV remote can acknowledge the modal',(t)async{
    final p=await open(t,version:'0.7.1',code:47,size:const Size(960,540));
    final button=find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).autofocus,isTrue);
    expect(t.getRect(button).bottom,lessThan(540));
    expect(t.takeException(),isNull);
    await t.runAsync(()=>Future<void>.delayed(appBackGate.cooldown));
    await t.sendKeyEvent(LogicalKeyboardKey.select);await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(p.getInt(WhatsNewController.acknowledgedKey),47);
  });
  testWidgets('preview leaves acknowledgment and preferences unchanged',(t)async{
    final p=await open(t,preview:true,saved:{AppPreferences.fastStartupKey:false});
    await confirm(t);
    expect(AppPreferences.nativeDirect(p),isTrue);
    expect(AppPreferences.fastStartup(p),isFalse);
    expect(p.containsKey(WhatsNewController.acknowledgedKey),isFalse);
    await t.tap(find.text('Open release'));await t.pumpAndSettle();
    expect(find.byType(AlertDialog),findsOneWidget);
  });
}

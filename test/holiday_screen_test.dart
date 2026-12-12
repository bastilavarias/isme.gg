import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/holiday/holiday_screen.dart';
import 'package:ismegg/playback_mascot.dart';
import 'package:ismegg/design.dart';

void main(){
  test('holiday campaign expires on January 2',(){
    expect(holidayActive(DateTime(2026,12,11)),isFalse);
    expect(holidayActive(DateTime(2026,12,12)),isTrue);
    expect(holidayActive(DateTime(2027,1,1,23,59)),isTrue);
    expect(holidayActive(DateTime(2027,1,2)),isFalse);
  });
  for(final size in [const Size(320,568),const Size(360,800),const Size(412,915),const Size(960,540),const Size(1280,720)]){
    testWidgets('holiday fits ${size.width}x${size.height}',(tester)async{
      tester.view.devicePixelRatio=1;
      tester.view.physicalSize=size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // A synthetic image, never real payment details.
      final qr=base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aSgAAAABJRU5ErkJggg==');
      var acknowledged=false;
      await tester.pumpWidget(MaterialApp(theme:cinemaTheme(),home:Builder(builder:(context)=>Scaffold(body:
        TextButton(onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>MediaQuery(
          data:MediaQueryData(size:size,disableAnimations:true),
          child:HolidayScreen(tv:size.width>size.height,qr:qr,
            acknowledge:()async{acknowledged=true;},onFacebook:(){})))),
          child:const Text('Open preview'))))));
      await tester.tap(find.text('Open preview'));
      await tester.pumpAndSettle();
      expect(find.byType(PlaybackMascot),findsOneWidget);
      expect(find.text('Happy Holidays!'),findsOneWidget);
      expect(find.text('Namamasko po!'),findsOneWidget);
      final button=find.text('Enjoy the holidays');
      expect(button.hitTestable(),findsOneWidget);
      expect(find.text('Follow us on Facebook').hitTestable(),findsOneWidget);
      for(final state in tester.stateList<ScrollableState>(find.byType(Scrollable))){
        expect(state.position.maxScrollExtent,lessThanOrEqualTo(1));
      }
      expect(tester.takeException(),isNull);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(acknowledged,isTrue);
    });
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/performance_recovery.dart';

void main(){
  Widget app(Future<void> Function() clear,{Key? key})=>MaterialApp(
    home:PerformanceRecoveryGate(key:key,clear:clear,
      child:const Scaffold(body:Text('Home ready'))));

  testWidgets('Cancel is safe, and every fresh mount asks again',(tester)async{
    var calls=0;
    Future<void> clear()async{calls++;}
    await tester.pumpWidget(app(clear,key:const ValueKey(1)));
    await tester.pumpAndSettle();
    expect(find.text('Is isme.gg getting slower?'),findsOneWidget);
    expect(find.text('Home ready'),findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(calls,0);
    expect(find.text('Home ready'),findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(clear,key:const ValueKey(2)));
    await tester.pumpAndSettle();
    expect(find.text('Is isme.gg getting slower?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls,0);
  });

  testWidgets('cleanup blocks Home and duplicate requests until success',(tester)async{
    final completion=Completer<void>();
    var calls=0;
    await tester.pumpWidget(app((){calls++;return completion.future;}));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear Local Data'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator),findsOneWidget);
    expect(find.text('Home ready'),findsNothing);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton,'Cancel')).onPressed,isNull);
    expect(calls,1);
    completion.complete();
    await tester.pumpAndSettle();
    expect(find.text("You're all set!"),findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Home ready'),findsOneWidget);
  });

  testWidgets('failed cleanup can be retried or cancelled',(tester)async{
    var calls=0;
    await tester.pumpWidget(app(()async{if(++calls==1)throw StateError('busy');}));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear Local Data'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not finish'),findsOneWidget);
    await tester.tap(find.text('Clear Local Data'));
    await tester.pumpAndSettle();
    expect(calls,2);
    expect(find.text("You're all set!"),findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/event_broadcast_page.dart';

void main(){
  testWidgets('unmapped event has one retry action and no channel picker',(tester)async{
    var retries=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:EventBroadcastUnavailable(onRetry:()=>retries++))));
    expect(find.text('Broadcast unavailable'),findsOneWidget);
    expect(find.text('Choose a channel'),findsNothing);
    expect(find.byType(ListTile),findsNothing);
    expect(find.byType(TextField),findsNothing);
    expect(find.byType(AlertDialog),findsNothing);
    await tester.tap(find.text('Retry'));
    expect(retries,1);
  });
}

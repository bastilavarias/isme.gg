import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/presence.dart';

void main() {
  testWidgets('heartbeat failures clear the count and recovery restores it', (tester) async {
    final calls = <bool>[];
    int? result = 3;
    final controller = PresenceController(request: (active, id) async {
      calls.add(active);
      return result;
    });
    controller.setActive(true);
    await tester.pump();
    expect(controller.online, 3);
    result = null;
    await tester.pump(const Duration(seconds: 30));
    expect(controller.online, isNull);
    result = 4;
    await tester.pump(const Duration(seconds: 30));
    expect(controller.online, 4);
    controller.setActive(false);
    await tester.pump();
    expect(controller.online, isNull);
    expect(calls, [true, true, true, false]);
    controller.dispose();
  });

  testWidgets('background during a heartbeat discards stale count and unregisters', (tester) async {
    final first = Completer<int?>();
    final calls = <bool>[];
    final controller = PresenceController(request: (active, id) {
      calls.add(active);
      return active ? first.future : Future.value(0);
    });
    controller.setActive(true);
    controller.setActive(false);
    first.complete(3);
    await tester.pump();
    expect(controller.online, isNull);
    expect(calls, [true, false]);
    controller.dispose();
  });

  testWidgets('timed-out request does not display an online count', (tester) async {
    final controller = PresenceController(request: (active, id) =>
      active ? Completer<int?>().future : Future.value(0));
    controller.setActive(true);
    await tester.pump(const Duration(seconds: 4));
    expect(controller.online, isNull);
    controller.dispose();
    await tester.pump();
  });

  testWidgets('indicator occupies no space without an available count', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(child: PresenceIndicator())));
    expect(tester.getSize(find.byType(PresenceIndicator)), Size.zero);
    expect(find.byIcon(Icons.circle), findsNothing);
  });
}

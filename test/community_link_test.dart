import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/community_link.dart';
import 'package:ismegg/design.dart';

void main() {
  test('QR matrix includes the quiet zone', () {
    expect(facebookUrl, 'https://www.facebook.com/profile.php?id=61597593624480');
    expect(facebookQrModules.length, 41);
    for (final row in facebookQrModules) {
      expect(row.length, 41);
      expect(row.substring(0, 4), '0000');
      expect(row.substring(37), '0000');
    }
    for (final row in [...facebookQrModules.take(4), ...facebookQrModules.skip(37)]) {
      expect(row, '0' * 41);
    }
  });

  for (final tv in [true, false]) {
    testWidgets('QR fallback on tv=$tv and select closes it', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: cinemaTheme(), home: Scaffold(
        body: Builder(builder: (context) => TextButton(
          onPressed: () => openFacebookPage(context, tv: tv, launch: (uri) async {
            expect(uri.toString(), facebookUrl);
            return false;
          }),
          child: const Text('Open preview'),
        )),
      )));
      await tester.tap(find.text('Open preview'));
      await tester.pumpAndSettle();
      expect(find.text(facebookLabel), findsOneWidget);
      expect(find.text(facebookUrl), findsOneWidget);
      expect(find.byWidgetPredicate((widget) => widget is CustomPaint &&
          widget.painter is FacebookQrPainter), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text(facebookLabel), findsNothing);
    });
  }

  testWidgets('mobile/desktop successful launch does not show QR', (tester) async {
    Uri? opened;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: Builder(builder: (context) => TextButton(
        onPressed: () => openFacebookPage(context, tv: false, launch: (uri) async {
          opened = uri;
          return true;
        }),
        child: const Text('Open preview'),
      )),
    )));
    await tester.tap(find.text('Open preview'));
    await tester.pumpAndSettle();
    expect(opened.toString(), facebookUrl);
    expect(find.text(facebookLabel), findsNothing);
  });
}

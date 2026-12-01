import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/live_page.dart';

void main() {
  testWidgets('lab exposes direct and opt-in peer modes', (tester) async {
    final selected = <DesktopLiveDemo>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DesktopLivePage(onPlay: selected.add))));
    expect(find.text('Direct HTTP fallback'), findsOneWidget);
    expect(find.text('Manual WebRTC pairing'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('live-hls')));
    await tester.tap(find.byKey(const ValueKey('live-dash')));
    await tester.tap(find.byKey(const ValueKey('live-peerHls')));
    expect(selected, [DesktopLiveDemo.hls, DesktopLiveDemo.dash, DesktopLiveDemo.peerHls]);
  });

  test('test sources are provider HTTPS manifests', () {
    for (final demo in DesktopLiveDemo.values) {
      final uri = Uri.parse(demo.url);
      expect(uri.scheme, 'https');
      expect(uri.host, 'demo.unified-streaming.com');
      expect(uri.path, endsWith(demo == DesktopLiveDemo.dash ? '.mpd' : '.m3u8'));
    }
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/live_sources.dart';

void main(){
  final first=LiveFeed.parse('Primary','https://example.org/primary.m3u8',LiveProtocol.hls)!;
  final second=LiveFeed.parse('Backup','https://example.org/backup.mpd',LiveProtocol.dash)!;

  test('sources are event-specific, deduplicated and removable',()async{
    final local=LocalLiveFeedProvider();
    final resolver=LiveSourceResolver([local]);
    addTearDown(resolver.close);
    local.add('a',first);
    local.add('a',first);
    local.add('b',second);
    expect(await resolver.sources('a'),[first]);
    expect(await resolver.sources('b'),[second]);
    expect(await resolver.sources('unknown'),isEmpty);
    local.remove('a',first.uri);
    expect(await resolver.sources('a'),isEmpty);
  });

  test('auto selection skips unavailable and invalid manifests',()async{
    final seen=<Uri>[];
    final resolver=LiveSourceResolver([],client:MockClient((req)async{
      seen.add(req.url);
      expect(req.followRedirects,isFalse);
      return req.url==first.uri?http.Response('<html>Not available</html>',200):
        http.Response('<?xml version="1.0"?><MPD type="dynamic"></MPD>',200);
    }));
    addTearDown(resolver.close);
    expect(await resolver.firstAvailable([first,second]),same(second));
    expect(seen,[first.uri,second.uri]);
  });

  test('no source is invented if none are available',()async{
    final resolver=LiveSourceResolver([],client:MockClient((_)async=>http.Response('',403)));
    addTearDown(resolver.close);
    expect(await resolver.firstAvailable([first,second]),isNull);
    expect(await resolver.firstAvailable([]),isNull);
  });

  test('publisher-mapped Ace sources never go through the HTTP probe',()async{
    final ace=LiveFeed.parseAce('Community event','aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa')!;
    final seen=<Uri>[];
    final resolver=LiveSourceResolver([],client:MockClient((req)async{
      seen.add(req.url);return http.Response('#EXTM3U',200);
    }));
    addTearDown(resolver.close);
    expect(await resolver.firstAvailable([ace]),isNull);
    expect(await resolver.firstAvailable([ace],allowMappedAce:true),same(ace));
    expect(seen,isEmpty);
    expect(await resolver.firstAvailable([ace,first],allowMappedAce:true),same(first));
    expect(seen,[first.uri]);
    expect(LiveFeed.parseAce('invalid','bad'),isNull);
  });

  test('manifest parser rejects HTML, non-HTTPS, userinfo and mismatched protocols',(){
    expect(LiveFeed.parse('x','https://example.org/watch.html',LiveProtocol.hls),isNull);
    expect(LiveFeed.parse('x','http://example.org/live.m3u8',LiveProtocol.hls),isNull);
    expect(LiveFeed.parse('x','https://a:b@example.org/live.m3u8',LiveProtocol.hls),isNull);
    expect(LiveFeed.parse('x','https://example.org/live.mpd',LiveProtocol.hls),isNull);
    expect(LiveFeed.parse('x','https://example.org/live.m3u8?token=demo',LiveProtocol.hls),isNotNull);
  });
}

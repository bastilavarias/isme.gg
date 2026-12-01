import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/ace_stream_readiness.dart';

void main(){
  final endpoint=Uri.parse('http://127.0.0.1:6878/ace/m/test/session.m3u8');
  const playlist='#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\nsegment.ts\n';
  Future<void> noDelay(Duration _)async{}

  test('empty and incomplete playlists are not ready',(){
    expect(AceStreamReadiness.classify(''),AceManifestState.waiting);
    expect(AceStreamReadiness.classify('#EXTM3U\n#EXTINF:6,\n'),AceManifestState.waiting);
    expect(AceStreamReadiness.classify('<html>error</html>'),AceManifestState.invalid);
    expect(AceStreamReadiness.classify(playlist),AceManifestState.ready);
    expect(AceStreamReadiness.classify('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\nchild.m3u8\n'),AceManifestState.ready);
  });

  test('temporary HTTP and empty playlist responses are retried on the same local URL',()async{
    final results=<AceManifestCheck>[];
    var calls=0;
    final readiness=AceStreamReadiness(delay:noDelay,clientFactory:()=>MockClient((request)async{
      expect(request.url,endpoint);
      expect(request.followRedirects,isFalse);
      calls++;
      if(calls==1)return http.Response('',503);
      if(calls==2)return http.Response('#EXTM3U\n',200);
      return http.Response(playlist,200);
    }));
    final check=await readiness.waitForPlaylist(endpoint,onAttempt:results.add);
    expect(check.ready,isTrue);
    expect(calls,3);
    expect(results.map((r)=>r.state),[AceManifestState.waiting,AceManifestState.waiting,AceManifestState.ready]);
    expect(results.map((r)=>r.status),[503,200,200]);
  });

  test('denial, redirects and non-playlist responses do not trigger retry',()async{
    for(final code in [401,403,302,200]){
      var calls=0;
      final readiness=AceStreamReadiness(delay:noDelay,clientFactory:()=>MockClient((_)async{
        calls++;
        return http.Response('<html>error</html>',code);
      }));
      final check=await readiness.waitForPlaylist(endpoint);
      expect(check.ready,isFalse);
      expect(check.status,code);
      expect(calls,1);
    }
  });

  test('retries are bounded and diagnostics preserve the HTTP status',()async{
    var calls=0;
    final readiness=AceStreamReadiness(delay:noDelay,clientFactory:()=>MockClient((_)async{
      calls++;return http.Response('',404);
    }));
    final check=await readiness.waitForPlaylist(endpoint);
    expect(check.state,AceManifestState.waiting);
    expect(check.attempt,4);
    expect(check.message,contains('HTTP 404'));
    expect(calls,4);
  });

  test('network timeouts are reported and retried without creating sessions',()async{
    var calls=0;
    final readiness=AceStreamReadiness(delay:noDelay,clientFactory:()=>MockClient((_)async{
      calls++;throw TimeoutException('private endpoint');
    }));
    final check=await readiness.waitForPlaylist(endpoint);
    expect(check.state,AceManifestState.timeout);
    expect(check.attempt,4);
    expect(calls,4);
    expect(check.message,isNot(contains('private endpoint')));
  });

  test('nonlocal URLs and cancellation never trigger network requests',()async{
    final readiness=AceStreamReadiness(delay:noDelay,clientFactory:()=>throw StateError('unexpected request'));
    expect((await readiness.waitForPlaylist(Uri.parse('https://example.test/ace/m/live.m3u8'))).state,AceManifestState.invalid);
    expect((await readiness.waitForPlaylist(endpoint,cancelled:()=>true)).state,AceManifestState.cancelled);
  });
}

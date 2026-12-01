import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/live_channel_catalog.dart';
import 'package:ismegg_desktop/live_publisher.dart';
import 'package:ismegg_desktop/live_sources.dart';
import 'package:ismegg_desktop/sports_catalog.dart';

void main(){
  final start=DateTime.utc(2026,12,1,11);
  final now=start.add(const Duration(hours:1));
  const hash='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const playlist='''#EXTM3U
#EXTINF:-1 tvg-id="community-a" native-playback="true",Community Sports
https://publisher.example/community.m3u8
#EXTINF:-1 tvg-id="community-a" native-playback="true" peer-redistribution="true",Community P2P
acestream://$hash
#EXTINF:-1 tvg-id="community-b" native-playback="true",Community Sports
https://publisher.example/other.mpd
#EXTINF:-1 tvg-id="denied",Not authorized
https://publisher.example/denied.m3u8
#EXTINF:-1 tvg-id="peer-denied" native-playback="true",No peer declaration
acestream://$hash
#EXTINF:-1 tvg-id="headers" native-playback="true",Header override
#EXTVLCOPT:http-referrer=https://example.org
https://publisher.example/headers.m3u8
''';
  String eventId(SportLeague league)=>league.hasSportsDb?'123':league==SportLeague.pool?'wpa:${'a'*32}':'${league.espnKey}:123';
  Map<String,dynamic> schedule(SportLeague league,{String id='community-a',bool peer=true})=> {
    'contentId':'fixture-1','eventKeys':[league.hasSportsDb?'thesportsdb:123':eventId(league)],'leagueId':league.id,
    'startsAt':'2026-12-01T11:00:00Z','endsAt':'2026-12-01T14:00:00Z',
    'expiresAt':'2026-12-01T15:00:00Z','nativePlayback':true,
    'channelIds':[id],'peerRedistribution':peer,
  };

  test('catalog accepts declared native feeds, rejects absent permission and unsupported directives',(){
    final channels=LiveChannelCatalog.parse(playlist);
    expect(channels.keys,unorderedEquals(['community-a','community-b']));
    expect(channels['community-a']!.length,2);
    expect(channels['community-b']!.single['protocol'],'dash');
    expect(channels['community-a']!.last['infohash'],hash);
  });

  test('exact channel IDs are joined with live events across competitions',(){
    for(final league in SportLeague.values){
      final parsed=PublisherDirectory.parse({'version':3,'channelCatalog':playlist,
        'broadcasts':[schedule(league)]},now).single;
      final event=SportsEvent(id:eventId(league),title:'Community fixture',league:league,start:start,status:'LIVE');
      expect(parsed.covers(event,now),isTrue);
      expect(parsed.feeds.map((f)=>f.protocol),[LiveProtocol.hls,LiveProtocol.ace]);
      expect(parsed.feeds.first.uri.path,'/community.m3u8');
      expect(parsed.covers(event,start.add(const Duration(hours:3))),isFalse);
      expect(parsed.covers(SportsEvent(id:'999',title:event.title,league:league,start:start,status:'LIVE'),now),isFalse);
      expect(parsed.covers(SportsEvent(id:eventId(league),title:event.title,league:league,start:start,status:'FT'),now),isFalse);
    }
  });

  test('unknown IDs and channel names do not resolve and P2P requires schedule opt-in',(){
    for(final id in ['unknown','Community Sports']){
      expect(PublisherDirectory.parse({'version':3,'channelCatalog':playlist,
        'broadcasts':[schedule(SportLeague.nba,id:id)]},now),isEmpty);
    }
    final parsed=PublisherDirectory.parse({'version':3,'channelCatalog':playlist,
      'broadcasts':[schedule(SportLeague.nba,peer:false)]},now).single;
    expect(parsed.feeds.single.protocol,LiveProtocol.hls);
  });
  test('bad catalogs fail safely',(){
    expect(()=>LiveChannelCatalog.parse('not a playlist'),throwsFormatException);
    expect(()=>LiveChannelCatalog.parse('#EXTM3U\n'+'x'*(192*1024)),throwsFormatException);
  });
}

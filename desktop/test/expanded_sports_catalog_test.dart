import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/sports_catalog.dart';
import 'package:ismegg_desktop/live_sources.dart';
import 'package:ismegg_desktop/live_publisher.dart';

void main(){
  final now=DateTime.utc(2026,12,1,8);
  Map<String,dynamic> fixture(String id)=>{'id':id,'name':'Community Blue at Community Gold',
    'date':'2026-12-01T11:00:00Z','status':{'type':{'state':'pre'}},
    'competitions':[{'broadcasts':[{'market':'national','names':['Community TV']},
      {'market':'away','names':['Community Regional']}]}]};
  test('NCAA divisions keep distinct provider identities and structured broadcast metadata',()async{
    final requests=<Uri>[];
    final catalog=SportsCatalog(clock:()=>now,experimentalNbaScoreboard:true,
      client:MockClient((request)async{
        requests.add(request.url);
        return http.Response(jsonEncode({'events':[fixture('123')]}),200);
      }));
    addTearDown(catalog.close);
    final men=(await catalog.load(SportLeague.ncaaMen)).single;
    final women=(await catalog.load(SportLeague.ncaaWomen)).single;
    expect(men.id,'espn-ncaam:123');
    expect(women.id,'espn-ncaaw:123');
    expect(men.broadcastKeys,{'espn-ncaam:123'});
    expect(women.broadcastKeys,{'espn-ncaaw:123'});
    expect(men.broadcastListings.first.market,'national');
    expect(men.broadcastListings.first.country,isNull);
    expect(men.broadcasterLabels,['Community TV (national)','Community Regional (away)']);
    expect(requests.every((r)=>r.host=='site.api.espn.com'&&r.queryParameters['groups']=='50'),isTrue);
    expect(requests.any((r)=>r.path.contains('/mens-college-basketball/')),isTrue);
    expect(requests.any((r)=>r.path.contains('/womens-college-basketball/')),isTrue);
    final count=requests.length;
    await catalog.load(SportLeague.ncaaMen,refresh:true);
    expect(requests.length,count);
  });
  test('structured ESPN broadcast medium prevents streaming labels becoming TV channels',(){
    final row=fixture('123');
    row['competitions']=[{
      'broadcasts':[
        {'market':'home','names':['Community Streaming CLE']},
        {'market':'national','names':['Community TV']},
      ],
      'geoBroadcasts':[
        {'type':{'id':'4','shortName':'Streaming'},'market':{'type':'Home'},
          'media':{'shortName':'Community Streaming CLE'},'lang':'en','region':'us'},
        {'type':{'id':'1','shortName':'TV'},'market':{'type':'National'},
          'media':{'shortName':'Community TV'},'lang':'en','region':'us'},
      ],
    }];
    final event=NbaScoreboard.parse({'events':[row]}).single;
    expect(event.broadcastListings,hasLength(2));
    final streaming=event.broadcastListings.first;
    expect(streaming.medium,'Streaming');
    expect(streaming.country,'us');
    expect(streaming.language,'en');
    expect(streaming.isLinearCandidate,isFalse);
    expect(event.broadcastListings.last.isLinearCandidate,isTrue);
  });
  test('disabled experimental provider hides unsupported competitions',()async{
    final catalog=SportsCatalog(experimentalNbaScoreboard:false,client:MockClient((_)async=>throw StateError('Unexpected request')));
    addTearDown(catalog.close);
    expect(catalog.competitions,contains(SportLeague.pool));
    expect(catalog.competitions,isNot(contains(SportLeague.ncaaMen)));
    expect(await catalog.load(SportLeague.ncaaMen),isEmpty);
  });
  test('official pool calendar yields tournament dates, never guessed live status',(){
    final events=SportsCatalog.parsePoolCalendar('''BEGIN:VCALENDAR
BEGIN:VEVENT
UID:MEC-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa@wpapool.com
DTSTART;TZID=Africa/Johannesburg:20261205T000000
SUMMARY:Community 10-Ball Championship
END:VEVENT
BEGIN:VEVENT
UID:MEC-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb@wpapool.com
DTSTART;VALUE=DATE:20261206
SUMMARY:Cancelled event
STATUS:CANCELLED
END:VEVENT
END:VCALENDAR''',now);
    final event=events.single;
    expect(event.calendarDate,DateTime.utc(2026,12,5));
    expect(event.broadcastKeys,{'wpa:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'});
    expect(event.statusLabel,isNot('Live (reported)'));
    expect(event.broadcastListings,isEmpty);
  });
  test('channel IDs distinguish regions and never manufacture an event source',(){
    final listings=SportsCatalog.parseBroadcastListings({'tvevent':[
      {'idEvent':'123','idChannel':'10','strChannel':'Community Sports','strCountry':'Philippines'},
      {'idEvent':'123','idChannel':'11','strChannel':'Community Sports','strCountry':'Australia'},
      {'idEvent':'999','idChannel':'12','strChannel':'Unrelated'},
    ]},'123');
    expect(listings.map((r)=>r.channelKey),['thesportsdb-channel:10','thesportsdb-channel:11']);
    final a=LiveFeed.parse('Same name','https://publisher.example/a.m3u8',LiveProtocol.hls,broadcasterKey:'thesportsdb-channel:11')!;
    final b=LiveFeed.parse('Same name','https://publisher.example/b.m3u8',LiveProtocol.hls,broadcasterKey:'thesportsdb-channel:10')!;
    expect(LiveSourceResolver.prioritizeBroadcasters([a,b],['thesportsdb-channel:10']),[b,a]);
    expect(LiveSourceResolver.prioritizeBroadcasters([],['thesportsdb-channel:10']),isEmpty);
    expect(LiveFeed.validBroadcasterKey('Community Sports'),isNull);
  });
  test('cross-competition ESPN mapping is rejected',(){
    final row={'contentId':'example','eventKeys':['espn-ncaaw:123'],'leagueId':SportLeague.ncaaMen.id,
      'startsAt':'2026-12-01T07:00:00Z','endsAt':'2026-12-01T10:00:00Z','expiresAt':'2026-12-01T11:00:00Z',
      'nativePlayback':true,'sources':[{'label':'Example','url':'https://publisher.example/a.m3u8','protocol':'hls'}]};
    expect(PublisherDirectory.parse({'version':2,'broadcasts':[row]},now),isEmpty);
    expect(PublisherDirectory.parse({'version':2,'broadcasts':[{...row,'eventKeys':['espn-ncaam:123']}]},now),hasLength(1));
  });
}

import 'dart:convert';
import 'package:http/http.dart' as http;

enum SportLeague {
  nba('Basketball', 'NBA', '4387',espnPath:'basketball/nba',espnKey:'espn-nba'),
  football('Football', 'Premier League', '4328',espnPath:'soccer/eng.1',espnKey:'espn-epl'),
  ufc('MMA', 'UFC', '4443'),
  f1('Motorsport', 'Formula 1', '4370'),
  ncaaMen('Basketball','NCAA Men','ncaa-men',espnPath:'basketball/mens-college-basketball',espnKey:'espn-ncaam',groups:'50'),
  ncaaWomen('Basketball','NCAA Women','ncaa-women',espnPath:'basketball/womens-college-basketball',espnKey:'espn-ncaaw',groups:'50'),
  collegeFootball('American football','NCAA Football','ncaa-football',espnPath:'football/college-football',espnKey:'espn-ncaaf',groups:'80'),
  nfl('American football','NFL','nfl',espnPath:'football/nfl',espnKey:'espn-nfl'),
  wnba('Basketball','WNBA','wnba',espnPath:'basketball/wnba',espnKey:'espn-wnba'),
  championsLeague('Football','Champions League','ucl',espnPath:'soccer/uefa.champions',espnKey:'espn-ucl'),
  laLiga('Football','La Liga','laliga',espnPath:'soccer/esp.1',espnKey:'espn-laliga'),
  serieA('Football','Serie A','serie-a',espnPath:'soccer/ita.1',espnKey:'espn-serie-a'),
  bundesliga('Football','Bundesliga','bundesliga',espnPath:'soccer/ger.1',espnKey:'espn-bundesliga'),
  one('MMA','ONE Championship','4495'),
  pfl('MMA','PFL','5430'),
  boxing('Boxing','Boxing','4445'),
  pool('Billiards','WPA Pool','wpa-pool'),
  snooker('Snooker','World Snooker','4555'),
  mlb('Baseball','MLB','mlb',espnPath:'baseball/mlb',espnKey:'espn-mlb'),
  nhl('Ice hockey','NHL','nhl',espnPath:'hockey/nhl',espnKey:'espn-nhl'),
  atp('Tennis','ATP World Tour','4464'),
  vnl('Volleyball','Men’s Nations League','5083'),
  motoGp('Motorsport','MotoGP','4407'),
  nascar('Motorsport','NASCAR Cup','4393'),
  pga('Golf','PGA Tour','4425');
  const SportLeague(this.sport, this.label, this.id,{this.espnPath,this.espnKey,this.groups});
  final String sport,label,id;
  final String? espnPath,espnKey,groups;
  bool get hasSportsDb=>RegExp(r'^\d+$').hasMatch(id);
  bool acceptsEventKey(String key){
    if(hasSportsDb&&RegExp(r'^thesportsdb:\d{1,20}$').hasMatch(key))return true;
    if(this==pool&&RegExp(r'^wpa:[a-f0-9]{32}$').hasMatch(key))return true;
    if(espnKey!=null&&key.startsWith('$espnKey:')&&
      RegExp(r'^\d{1,20}$').hasMatch(key.substring(espnKey!.length+1)))return true;
    return false;
  }
}

/// Schedule metadata only. Market (e.g. home/away) is not a territory.
class BroadcasterListing {
  const BroadcasterListing({required this.name,required this.provider,this.country,this.market,this.channelKey,this.medium,this.language});
  final String name,provider;
  final String? country,market,channelKey,medium,language;
  // A provider's streaming or radio label is not a linear TV channel identity.
  bool get isLinearCandidate=>medium==null||medium!.toLowerCase()=='tv';
  String get label=>country!=null?'$name ($country)':market!=null?'$name ($market)':name;
  static List<BroadcasterListing> unique(Iterable<BroadcasterListing> rows){
    final distinct=<String,BroadcasterListing>{};
    for(final row in rows){
      final key=[row.provider,row.channelKey??row.name,row.country??'',row.market??'',row.medium??''].join('|').toLowerCase();
      distinct.putIfAbsent(key,()=>row);
    }
    return distinct.values.take(40).toList(growable:false);
  }
}

class SportsEvent {
  const SportsEvent({required this.id, required this.title, required this.league,
    required this.start, required this.status,this.artwork,this.homeTeam,this.awayTeam,this.statusSource='TheSportsDB',this.providerAliases=const [],this.broadcasterLabels=const [],this.calendarDate,this.broadcastListings=const []});
  final DateTime? calendarDate;
  final List<BroadcasterListing> broadcastListings;
  final List<String> broadcasterLabels;
  final List<String> providerAliases;
  Set<String> get broadcastKeys=>{
    if(league.hasSportsDb&&RegExp(r'^\d{1,20}$').hasMatch(id))'thesportsdb:$id',
    if(league.acceptsEventKey(id))id,
    ...providerAliases.where(league.acceptsEventKey),
  };
  final String statusSource;
  final String? artwork,homeTeam,awayTeam;
  final String id, title, status;
  final SportLeague league;
  final DateTime? start;

  String get statusLabel {
    final value = status.toUpperCase().trim();
    if (const ['FT','AET','PEN','FINISHED','FINAL','MATCH FINISHED','COMPLETED'].contains(value)) return 'Finished';
    if (const ['LIVE','IN PLAY','IN PROGRESS','IN_PROGRESS','1H','2H','HT','Q1','Q2','Q3','Q4','OT'].contains(value)) return 'Live (reported)';
    if (const ['PST','POSTPONED','CANC','CANCELLED','CANCELED','SUSP','SUSPENDED'].contains(value)) return 'Postponed / cancelled';
    if (calendarDate!=null){
      final today=DateTime.now();
      if(calendarDate!.isAfter(DateTime.utc(today.year,today.month,today.day)))return 'Upcoming';
      return 'Status unconfirmed';
    }
    if (start != null && start!.isAfter(DateTime.now())) return 'Upcoming';
    return 'Status unconfirmed';
  }

  static String? imageUrl(Object? value){
    if(value is! String||value.length>2048)return null;
    final uri=Uri.tryParse(value);
    if(uri==null||uri.scheme!='https'||uri.userInfo.isNotEmpty||uri.hasFragment)return null;
    if(!['www.thesportsdb.com','thesportsdb.com','images.thesportsdb.com'].contains(uri.host))return null;
    return uri.toString();
  }
  static String? teamName(Object? value)=>value is String&&value.trim().isNotEmpty&&value.length<=120?value.trim():null;

  static SportsEvent? fromJson(Map row, SportLeague league) {
    final id = row['idEvent']?.toString() ?? '';
    final title = row['strEvent']?.toString().trim() ?? '';
    if (!RegExp(r'^\d{1,20}$').hasMatch(id) || title.isEmpty || title.length > 240 ||
        row['idLeague']?.toString() != league.id) return null;
    final raw = row['strTimestamp']?.toString() ?? '';
    // TheSportsDB timestamps are UTC. Do not invent a time when missing.
    final start = raw.isEmpty ? null : DateTime.tryParse(
      RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(raw) ? raw : '${raw}Z')?.toLocal();
    return SportsEvent(id:id,title:title,league:league,start:start,
      status:row['strStatus']?.toString() ?? '',
      artwork:imageUrl(row['strThumb'])??imageUrl(row['strFanart'])??imageUrl(row['strBanner']),
      homeTeam:teamName(row['strHomeTeam']),awayTeam:teamName(row['strAwayTeam']));
  }
}

/// Experimental supplemental NBA scoreboard. No credentials or media URLs.
class NbaScoreboard {
  static List<SportsEvent> parse(dynamic data,{SportLeague league=SportLeague.nba}){
    if(league.espnKey==null||data is! Map||data['events'] is! List)throw const FormatException('Invalid scoreboard');
    final events=<SportsEvent>[];
    for(final row in (data['events'] as List).whereType<Map>().take(400)){
      final id=row['id']?.toString()??'';
      final start=DateTime.tryParse(row['date']?.toString()??'')?.toLocal();
      final title=SportsEvent.teamName(row['name']);
      if(!RegExp(r'^\d{1,20}$').hasMatch(id)||start==null||title==null)continue;
      final status=row['status'];
      final type=status is Map?status['type']:null;
      if(type is! Map)continue;
      final name=type['name']?.toString()??'';
      final state=type['state']?.toString()??'';
      final normalized= name.contains('POSTPONED')||name.contains('CANCELED')||name.contains('CANCELLED')||name.contains('SUSPENDED')
        ?'PST':type['completed']==true||state=='post'?'FT':state=='in'?'LIVE':state=='pre'?'NS':'';
      String? home,away;
      final broadcasters=<String>{};
      final broadcastListings=<BroadcasterListing>[];
      final competitions=row['competitions'];
      if(competitions is List&&competitions.isNotEmpty&&competitions.first is Map){
        final competition=competitions.first as Map;
        // geoBroadcasts includes the medium and territory that the simpler
        // broadcasts array omits. Prefer structured records for the same label.
        final geo=competition['geoBroadcasts'];
        final structured=<String>{};
        if(geo is List){
          for(final entry in geo.whereType<Map>().take(40)){
            final media=entry['media'],type=entry['type'],market=entry['market'];
            final channel=media is Map?SportsEvent.teamName(media['shortName']):null;
            if(channel==null)continue;
            final marketName=market is Map?SportsEvent.teamName(market['type'])?.toLowerCase():null;
            final medium=type is Map?SportsEvent.teamName(type['shortName']):null;
            final territory=SportsEvent.teamName(entry['region']);
            final language=SportsEvent.teamName(entry['lang']);
            structured.add(channel.toLowerCase());
            broadcasters.add(marketName==null?channel:'$channel ($marketName)');
            broadcastListings.add(BroadcasterListing(name:channel,provider:'ESPN',
              market:marketName,country:territory,medium:medium,language:language));
          }
        }
        final listings=competition['broadcasts'];
        if(listings is List){
          for(final listing in listings.whereType<Map>().take(20)){
            final names=listing['names'];
            final market=SportsEvent.teamName(listing['market']);
            if(names is! List)continue;
            for(final raw in names.take(10)){
              final name=SportsEvent.teamName(raw);
              if(name!=null&&!structured.contains(name.toLowerCase())){
                broadcasters.add(market==null?name:'$name ($market)');
                broadcastListings.add(BroadcasterListing(name:name,provider:'ESPN',market:market));
              }
            }
          }
        }
        final competitors=competition['competitors'];
        if(competitors is List){
          for(final entry in competitors.whereType<Map>()){
            final team=entry['team'];
            if(team is! Map)continue;
            final value=SportsEvent.teamName(team['displayName']);
            if(entry['homeAway']=='home')home=value;
            if(entry['homeAway']=='away')away=value;
          }
        }
      }
      events.add(SportsEvent(id:'${league.espnKey}:$id',title:home!=null&&away!=null?'$home vs $away':title,
        league:league,start:start,status:normalized,homeTeam:home,awayTeam:away,statusSource:'ESPN',broadcasterLabels:broadcasters.take(20).toList(growable:false),
        broadcastListings:BroadcasterListing.unique(broadcastListings)));
    }
    return events;
  }

  static String _team(String name)=>name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'),'')
    .replaceFirst(RegExp(r'^losangelesclippers$'),'laclippers');
  static Set<String> _teams(SportsEvent event){
    final parts=event.homeTeam!=null&&event.awayTeam!=null?[event.homeTeam!,event.awayTeam!]:
      event.title.split(RegExp(r'\s+(?:vs\.?|at)\s+',caseSensitive:false));
    return parts.map(_team).where((v)=>v.isNotEmpty).toSet();
  }
  static bool sameFixture(SportsEvent a,SportsEvent b){
    if(a.league!=b.league||a.start==null||b.start==null||
        a.start!.difference(b.start!).abs()>const Duration(minutes:30))return false;
    final x=_teams(a),y=_teams(b);
    return x.length==2&&y.length==2&&x.containsAll(y);
  }
  static List<SportsEvent> merge(List<SportsEvent> base,List<SportsEvent> scoreboard){
    final events=<SportsEvent>[...base];
    for(final fresh in scoreboard){
      final exact=events.indexWhere((e)=>e.league==fresh.league&&e.id==fresh.id);
      final matches=[for(var i=0;i<events.length;i++)if(!events[i].id.startsWith('espn-')&&sameFixture(events[i],fresh))i];
      final index=exact>=0?exact:matches.length==1?matches.single:-1;
      if(index<0){events.add(fresh);continue;}
      if(exact<0&&events[index].broadcastKeys.any((k)=>k.startsWith('espn-')&&k!=fresh.id)){events.add(fresh);continue;}
      final old=events[index];
      // Keep publisher/favorite identity when we can match both teams and start.
      events[index]=SportsEvent(id:old.id,title:old.title,league:old.league,
        start:fresh.start,status:fresh.status.isEmpty?old.status:fresh.status,
        artwork:old.artwork,homeTeam:old.homeTeam??fresh.homeTeam,awayTeam:old.awayTeam??fresh.awayTeam,
        statusSource:fresh.status.isEmpty?old.statusSource:fresh.statusSource,
        broadcasterLabels:{...old.broadcasterLabels,...fresh.broadcasterLabels}.take(20).toList(growable:false),
        broadcastListings:BroadcasterListing.unique([...old.broadcastListings,...fresh.broadcastListings]),
        providerAliases:{...old.providerAliases,
          if(old.id==fresh.id||(old.start!=null&&fresh.start!=null&&old.start!.difference(fresh.start!).abs()<=const Duration(minutes:30)))...fresh.broadcastKeys,
        }.toList(growable:false));
    }
    return events;
  }
}

class SportsCatalog {
  SportsCatalog({http.Client? client,DateTime Function()? clock,
    this.experimentalNbaScoreboard=const bool.fromEnvironment('ISME_DESKTOP_PUBLIC_BUILD')==false})
    :_client=client??http.Client(),_clock=clock??DateTime.now;
  final http.Client _client;
  final DateTime Function() _clock;
  final bool experimentalNbaScoreboard;
  final _cache = <SportLeague, ({DateTime at, List<SportsEvent> events})>{};
  List<SportLeague> get competitions=>SportLeague.values.where((l)=>l.hasSportsDb||l==SportLeague.pool||experimentalNbaScoreboard).toList(growable:false);

  Future<List<SportsEvent>> load(SportLeague league, {bool refresh = false}) async {
    final cached = _cache[league];
    final baseLeague=const [SportLeague.nba,SportLeague.football,SportLeague.ufc,SportLeague.f1].contains(league);
    final ttl=baseLeague?const Duration(minutes:1):const Duration(minutes:5);
    if (cached != null && _clock().difference(cached.at) < ttl && (!refresh||!baseLeague)) {
      return cached.events;
    }
    final now = _clock().toUtc();
    if(league==SportLeague.pool){
      if(cached!=null&&now.difference(cached.at)<const Duration(hours:1))return cached.events;
      final response=await _client.get(Uri.https('wpapool.com','/',{'mec-ical-feed':'1'})).timeout(const Duration(seconds:12));
      if(response.statusCode!=200||response.bodyBytes.length>512*1024)throw StateError('Pool calendar unavailable');
      final events=parsePoolCalendar(utf8.decode(response.bodyBytes),now);
      _cache[league]=(at:now,events:events);
      return events;
    }
    if(!league.hasSportsDb&&!experimentalNbaScoreboard)return [];
    final day = now.toIso8601String().substring(0,10);
    Future<List<SportsEvent>> request(String path, Map<String,String> query) async {
      final uri = Uri.https('www.thesportsdb.com','/api/v1/json/123/$path',query);
      final response = await _client.get(uri).timeout(const Duration(seconds:12));
      if (response.statusCode != 200 || response.bodyBytes.length > 1024*1024) {
        throw StateError('Sports schedule unavailable');
      }
      return parseEvents(jsonDecode(response.body),league);
    }
    Future<List<SportsEvent>?> safe(Future<List<SportsEvent>> operation)async{
      try{return await operation;}catch(_){return null;}
    }
    Future<List<SportsEvent>> scoreboard(DateTime date)async{
      final key=date.toIso8601String().substring(0,10).replaceAll('-','');
      final uri=Uri.https('site.api.espn.com','/apis/site/v2/sports/${league.espnPath}/scoreboard',{
        'dates':key,if(league!=SportLeague.nba)'limit':'400',if(league.groups!=null)'groups':league.groups!,
      });
      final response=await _client.get(uri).timeout(const Duration(seconds:10));
      if(response.statusCode!=200||response.bodyBytes.length>8*1024*1024)throw StateError('Scoreboard unavailable');
      return NbaScoreboard.parse(jsonDecode(response.body),league:league);
    }
    final results=await Future.wait([
      if(league.hasSportsDb)...[
        safe(request('eventsday.php',{'d':day,'l':league.id})),
        safe(request('eventsnextleague.php',{'id':league.id})),
        if(baseLeague)safe(request('eventspastleague.php',{'id':league.id}))else Future<List<SportsEvent>?>.value(null),
      ]else ...[Future<List<SportsEvent>?>.value([]),Future<List<SportsEvent>?>.value([]),Future<List<SportsEvent>?>.value([])],
      if(league.espnPath!=null&&experimentalNbaScoreboard)...[
        safe(scoreboard(now.subtract(const Duration(days:1)))),
        safe(scoreboard(now)),
        if(league!=SportLeague.nba)safe(scoreboard(now.add(const Duration(days:1)))),
      ],
    ]);
    if((league.hasSportsDb?results:results.skip(3)).every((r)=>r==null))throw StateError('Sports schedule unavailable');
    final merged=<String,SportsEvent>{};
    for(final list in results.take(3).toList().reversed){
      for(final event in list??const <SportsEvent>[]){merged[event.id]=event;}
    }
    // Keep recent games that cross midnight; do not bring in old results.
    final cutoff=now.subtract(const Duration(hours:24));
    final base=merged.values.where((e)=>e.start==null||e.start!.isAfter(cutoff)).toList();
    final supplemental=results.skip(3).whereType<List<SportsEvent>>().expand((r)=>r)
      .where((e)=>e.start!=null&&e.start!.isAfter(cutoff)).toList();
    final events=NbaScoreboard.merge(base,supplemental)..sort((a,b) =>
      (a.start ?? DateTime(9999)).compareTo(b.start ?? DateTime(9999)));
    _cache[league] = (at:_clock(),events:events);
    return events;
  }

  /// The official WPA iCalendar is a tournament calendar, not live telemetry.
  static List<SportsEvent> parsePoolCalendar(String raw,DateTime now){
    if(!raw.startsWith('BEGIN:VCALENDAR')||raw.length>512*1024)throw const FormatException('Invalid WPA calendar');
    final lines=const LineSplitter().convert(raw.replaceAll(RegExp(r'\r?\n[ \t]'),''));
    final events=<String,SportsEvent>{};
    Map<String,String>? fields;
    for(final line in lines){
      if(line=='BEGIN:VEVENT'){fields={};continue;}
      if(line=='END:VEVENT'){
        final row=fields;fields=null;
        if(row==null)continue;
        final uid=RegExp(r'^MEC-([a-f0-9]{32})@wpapool\.com$').firstMatch(row['UID']??'')?.group(1);
        final date=RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T\d{6}Z?)?$').firstMatch(row['DTSTART']??'');
        final title=SportsEvent.teamName(row['SUMMARY']?.replaceAll(r'\,',',').replaceAll(r'\;',';').replaceAll(r'\n',' '));
        if(uid==null||date==null||title==null||row['STATUS']=='CANCELLED')continue;
        final start=DateTime.tryParse('${date.group(1)}-${date.group(2)}-${date.group(3)}T00:00:00Z');
        if(start==null||start.isBefore(now.subtract(const Duration(days:1)))||
          start.isAfter(now.add(const Duration(days:60))))continue;
        events[uid]=SportsEvent(id:'wpa:$uid',title:title,league:SportLeague.pool,
          start:start,calendarDate:start,status:'',statusSource:'WPA calendar');
        if(events.length>=100)break;
      }else if(fields!=null){
        final split=line.indexOf(':');
        if(split>0)fields[line.substring(0,split).split(';').first]=line.substring(split+1);
      }
    }
    return events.values.toList()..sort((a,b)=>a.start!.compareTo(b.start!));
  }

  /// Informational TV schedule only. Never resolve a media URI by name.
  static List<BroadcasterListing> parseBroadcastListings(Object? data,String eventId){
    if(data is! Map||data['tvevent'] is! List)return [];
    final result=<BroadcasterListing>[];
    for(final row in (data['tvevent'] as List).whereType<Map>().take(100)){
      if(row['idEvent']?.toString()!=eventId)continue;
      final name=SportsEvent.teamName(row['strChannel']);
      final country=SportsEvent.teamName(row['strCountry']);
      final channelId=row['idChannel']?.toString()??'';
      if(name!=null)result.add(BroadcasterListing(name:name,provider:'TheSportsDB',country:country,
        channelKey:RegExp(r'^\d{1,20}$').hasMatch(channelId)?'thesportsdb-channel:$channelId':null));
    }
    return BroadcasterListing.unique(result);
  }
  static List<String> parseBroadcasters(Object? data,String eventId)=>
    parseBroadcastListings(data,eventId).map((r)=>r.label).toSet().take(20).toList(growable:false);

  final _broadcastCache=<String,({DateTime at,List<BroadcasterListing> listings})>{};

  Future<List<BroadcasterListing>> broadcastListings(SportsEvent event)async{
    final labels=<BroadcasterListing>[...event.broadcastListings];
    final ids=event.broadcastKeys.where((key)=>RegExp(r'^thesportsdb:\d{1,20}$').hasMatch(key));
    if(ids.length==1){
      final id=ids.single.split(':').last;
      final cached=_broadcastCache[id];
      if(cached!=null&&_clock().difference(cached.at)<const Duration(minutes:5)){
        labels.addAll(cached.listings);
      }else{
        try{
          final url=Uri.https('www.thesportsdb.com','/api/v1/json/123/lookuptv.php',{'id':id});
          final response=await _client.get(url).timeout(const Duration(seconds:5));
          if(response.statusCode==200&&response.bodyBytes.length<=256*1024){
            final records=parseBroadcastListings(jsonDecode(response.body),id);
            if(_broadcastCache.length>=256)_broadcastCache.remove(_broadcastCache.keys.first);
            _broadcastCache[id]=(at:_clock(),listings:records);
            labels.addAll(records);
          }
        }catch(_){/* Metadata is optional; never block playback. */}
      }
    }
    return BroadcasterListing.unique(labels);
  }

  Future<List<String>> broadcasterLabels(SportsEvent event)async=>
    {...event.broadcasterLabels,...(await broadcastListings(event)).map((r)=>r.label)}.take(20).toList(growable:false);

  static List<SportsEvent> parseEvents(dynamic data, SportLeague league) {
    if (data is! Map || !data.containsKey('events')) throw const FormatException('Invalid sports data');
    final rows = data['events'];
    if (rows == null) return [];
    if (rows is! List) throw const FormatException('Invalid event rows');
    return rows.whereType<Map>().map((row)=>SportsEvent.fromJson(row,league)).whereType<SportsEvent>().take(100).toList();
  }
  void close() => _client.close();
}

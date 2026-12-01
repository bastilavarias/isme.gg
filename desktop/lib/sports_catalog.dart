import 'dart:convert';
import 'package:http/http.dart' as http;

enum SportLeague {
  nba('Basketball', 'NBA', '4387'),
  football('Football', 'Premier League', '4328'),
  ufc('MMA', 'UFC', '4443'),
  f1('Motorsport', 'Formula 1', '4370');
  const SportLeague(this.sport, this.label, this.id);
  final String sport,label,id;
}

class SportsEvent {
  const SportsEvent({required this.id, required this.title, required this.league,
    required this.start, required this.status,this.artwork,this.homeTeam,this.awayTeam,this.statusSource='TheSportsDB',this.providerAliases=const [],this.broadcasterLabels=const []});
  final List<String> broadcasterLabels;
  final List<String> providerAliases;
  Set<String> get broadcastKeys=>{
    if(RegExp(r'^\d{1,20}$').hasMatch(id))'thesportsdb:$id',
    if(league==SportLeague.nba&&RegExp(r'^espn-nba:\d{1,20}$').hasMatch(id))id,
    ...providerAliases,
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
  static List<SportsEvent> parse(dynamic data){
    if(data is! Map||data['events'] is! List)throw const FormatException('Invalid NBA scoreboard');
    final events=<SportsEvent>[];
    for(final row in (data['events'] as List).whereType<Map>().take(100)){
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
      final competitions=row['competitions'];
      if(competitions is List&&competitions.isNotEmpty&&competitions.first is Map){
        final competition=competitions.first as Map;
        final listings=competition['broadcasts'];
        if(listings is List){
          for(final listing in listings.whereType<Map>().take(20)){
            final names=listing['names'];
            final market=SportsEvent.teamName(listing['market']);
            if(names is! List)continue;
            for(final raw in names.take(10)){
              final name=SportsEvent.teamName(raw);
              if(name!=null)broadcasters.add(market==null?name:'$name ($market)');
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
      events.add(SportsEvent(id:'espn-nba:$id',title:home!=null&&away!=null?'$home vs $away':title,
        league:SportLeague.nba,start:start,status:normalized,homeTeam:home,awayTeam:away,statusSource:'ESPN',broadcasterLabels:broadcasters.take(20).toList(growable:false)));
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
        a.start!.difference(b.start!).abs()>const Duration(hours:3))return false;
    final x=_teams(a),y=_teams(b);
    return x.length==2&&y.length==2&&x.containsAll(y);
  }
  static List<SportsEvent> merge(List<SportsEvent> base,List<SportsEvent> scoreboard){
    final events=<SportsEvent>[...base];
    for(final fresh in scoreboard){
      final exact=events.indexWhere((e)=>e.id==fresh.id);
      final matches=[for(var i=0;i<events.length;i++)if(sameFixture(events[i],fresh))i];
      final index=exact>=0?exact:matches.length==1?matches.single:-1;
      if(index<0){events.add(fresh);continue;}
      final old=events[index];
      // Keep publisher/favorite identity when we can match both teams and start.
      events[index]=SportsEvent(id:old.id,title:old.title,league:old.league,
        start:fresh.start,status:fresh.status.isEmpty?old.status:fresh.status,
        artwork:old.artwork,homeTeam:old.homeTeam??fresh.homeTeam,awayTeam:old.awayTeam??fresh.awayTeam,
        statusSource:fresh.status.isEmpty?old.statusSource:fresh.statusSource,
        broadcasterLabels:{...old.broadcasterLabels,...fresh.broadcasterLabels}.take(20).toList(growable:false),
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

  Future<List<SportsEvent>> load(SportLeague league, {bool refresh = false}) async {
    final cached = _cache[league];
    if (!refresh && cached != null && _clock().difference(cached.at) < const Duration(minutes:1)) {
      return cached.events;
    }
    final now = _clock().toUtc();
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
      final uri=Uri.https('site.api.espn.com','/apis/site/v2/sports/basketball/nba/scoreboard',{'dates':key});
      final response=await _client.get(uri).timeout(const Duration(seconds:10));
      if(response.statusCode!=200||response.bodyBytes.length>2*1024*1024)throw StateError('Scoreboard unavailable');
      return NbaScoreboard.parse(jsonDecode(response.body));
    }
    final results=await Future.wait([
      safe(request('eventsday.php',{'d':day,'l':league.id})),
      safe(request('eventsnextleague.php',{'id':league.id})),
      safe(request('eventspastleague.php',{'id':league.id})),
      if(league==SportLeague.nba&&experimentalNbaScoreboard)...[
        safe(scoreboard(now.subtract(const Duration(days:1)))),
        safe(scoreboard(now)),
      ],
    ]);
    if(results.every((r)=>r==null))throw StateError('Sports schedule unavailable');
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

  /// Informational TV schedule only. Never resolve a media URI by name.
  static List<String> parseBroadcasters(Object? data,String eventId){
    if(data is! Map||data['tvevent'] is! List)return [];
    final result=<String>{};
    for(final row in (data['tvevent'] as List).whereType<Map>().take(100)){
      if(row['idEvent']?.toString()!=eventId)continue;
      final name=SportsEvent.teamName(row['strChannel']);
      final country=SportsEvent.teamName(row['strCountry']);
      if(name!=null)result.add(country==null?name:'$name ($country)');
    }
    return result.take(20).toList(growable:false);
  }

  Future<List<String>> broadcasterLabels(SportsEvent event)async{
    final labels=<String>{...event.broadcasterLabels};
    final ids=event.broadcastKeys.where((key)=>RegExp(r'^thesportsdb:\d{1,20}$').hasMatch(key));
    if(ids.length==1){
      final id=ids.single.split(':').last;
      try{
        final url=Uri.https('www.thesportsdb.com','/api/v1/json/123/lookuptv.php',{'id':id});
        final response=await _client.get(url).timeout(const Duration(seconds:5));
        if(response.statusCode==200&&response.bodyBytes.length<=256*1024){
          labels.addAll(parseBroadcasters(jsonDecode(response.body),id));
        }
      }catch(_){/* Metadata is optional; never block playback. */}
    }
    return labels.take(20).toList(growable:false);
  }

  static List<SportsEvent> parseEvents(dynamic data, SportLeague league) {
    if (data is! Map || !data.containsKey('events')) throw const FormatException('Invalid sports data');
    final rows = data['events'];
    if (rows == null) return [];
    if (rows is! List) throw const FormatException('Invalid event rows');
    return rows.whereType<Map>().map((row)=>SportsEvent.fromJson(row,league)).whereType<SportsEvent>().take(100).toList();
  }
  void close() => _client.close();
}

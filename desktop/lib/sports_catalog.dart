import 'dart:convert';
import 'package:http/http.dart' as http;

enum SportLeague {
  nba('Basketball', 'NBA', '4387', 'NBA League Pass', 'https://www.nba.com/league-pass-purchase?localsite=philippines'),
  football('Football', 'Premier League', '4328', 'Official broadcaster directory', 'https://www.premierleague.com/en/media/broadcasters'),
  ufc('MMA', 'UFC', '4443', 'UFC viewing options', 'https://www.ufc.com/events'),
  f1('Motorsport', 'Formula 1', '4370', 'F1 broadcast information', 'https://www.formula1.com/en/information/f1-broadcast-information.45y3LNsT1D6VoK0ZmX8ciJ');
  const SportLeague(this.sport, this.label, this.id, this.watchLabel, this.watchUrl);
  final String sport, label, id, watchLabel, watchUrl;
}

class SportsEvent {
  const SportsEvent({required this.id, required this.title, required this.league,
    required this.start, required this.status,this.artwork,this.homeTeam,this.awayTeam});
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

class SportsCatalog {
  SportsCatalog({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  final _cache = <SportLeague, ({DateTime at, List<SportsEvent> events})>{};

  Future<List<SportsEvent>> load(SportLeague league, {bool refresh = false}) async {
    final cached = _cache[league];
    if (!refresh && cached != null && DateTime.now().difference(cached.at) < const Duration(minutes:5)) {
      return cached.events;
    }
    final now = DateTime.now().toUtc();
    final day = now.toIso8601String().substring(0,10);
    Future<List<SportsEvent>> request(String path, Map<String,String> query) async {
      final uri = Uri.https('www.thesportsdb.com','/api/v1/json/123/$path',query);
      final response = await _client.get(uri).timeout(const Duration(seconds:12));
      if (response.statusCode != 200 || response.bodyBytes.length > 1024*1024) {
        throw StateError('Sports schedule unavailable');
      }
      return parseEvents(jsonDecode(response.body),league);
    }
    final results = await Future.wait([
      request('eventsday.php',{'d':day,'l':league.id}),
      request('eventsnextleague.php',{'id':league.id}),
    ]);
    final merged = <String,SportsEvent>{};
    for (final list in results.reversed) {
      for (final event in list) { merged[event.id] = event; }
    }
    final events = merged.values.toList()..sort((a,b) =>
      (a.start ?? DateTime(9999)).compareTo(b.start ?? DateTime(9999)));
    _cache[league] = (at:DateTime.now(),events:events);
    return events;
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

import 'ace_live.dart';
import 'sports_catalog.dart';

/// Match names conservatively. A title match is not proof of a live feed,
/// event identity, or authorization. Never auto-play an unverified search hit.
class EventBroadcastMatcher {
  static String normalize(String value)=>value.toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'),' ').trim();
  static String? query(SportsEvent event){
    final title=event.title.trim();
    return title.isNotEmpty&&title.length<=120?title:null;
  }
  static bool isReplay(AceLiveResult result)=>RegExp(r'\b(replay|highlights|recap|recorded)\b').hasMatch(normalize(result.name));

  static Set<String> _aliases(String participant,SportLeague league){
    final name=normalize(participant);
    if(name.length<3)return {};
    final words=name.split(' ');
    final aliases=<String>{name};
    if(league==SportLeague.nba){
      aliases.add(name.endsWith('trail blazers')?'trail blazers':words.last);
    }else if(league==SportLeague.football){
      final withoutClubWords=words.where((w)=>!const ['fc','afc','cf','sc','football','club'].contains(w)).join(' ');
      aliases.add(withoutClubWords);
    }else if(league==SportLeague.ufc){
      aliases.add(words.last);
    }
    return aliases.where((a)=>a==name||a.length>=4).toSet();
  }

  static bool _contains(String title,String phrase)=>' $title '.contains(' $phrase ');

  static bool _matchesNamedEvent(SportsEvent event,String title){
    final eventName=normalize(event.title);
    final generic={normalize(event.league.label),normalize(event.league.sport),'live','race','event'};
    if(eventName.length<5||generic.contains(eventName))return false;
    return _contains(title,eventName);
  }

  static List<String> fallbackQueries(SportsEvent event){
    final seen=<String>{normalize(event.title)};
    return [for(final term in [event.league.label,event.league.sport])
      if(term.trim().isNotEmpty&&seen.add(normalize(term)))term];
  }

  static bool matches(SportsEvent event,AceLiveResult result){
    final title=normalize(result.name);
    final teams=event.homeTeam!=null&&event.awayTeam!=null
      ?[event.homeTeam!,event.awayTeam!]
      :event.title.split(RegExp(r'\s+(?:vs\.?|at)\s+',caseSensitive:false));
    if(isReplay(result))return false;
    // Race weekends and named fight cards may have no pair of participants.
    if(teams.length!=2||event.league==SportLeague.f1)return _matchesNamedEvent(event,title);
    final a=_aliases(teams[0],event.league),b=_aliases(teams[1],event.league);
    // A shared nickname or surname alone must not match both participants.
    final common=a.intersection(b);
    a.removeAll(common);b.removeAll(common);
    return a.any((name)=>_contains(title,name))&&b.any((name)=>_contains(title,name));
  }
}

/// Discovery is independent of the player and its widget tree.
/// These are search candidates, never verified event mappings.
class EventDiscoveryResult {
  const EventDiscoveryResult({required this.matches,required this.channels});
  final List<AceLiveResult> matches,channels;
}

class EventBroadcastDiscovery {
  const EventBroadcastDiscovery(this.search);
  final Future<List<AceLiveResult>> Function(String) search;

  Future<EventDiscoveryResult> discover(SportsEvent event,{bool Function()? cancelled})async{
    final query=EventBroadcastMatcher.query(event);
    if(query==null)return const EventDiscoveryResult(matches:[],channels:[]);
    final rows=<String,AceLiveResult>{};
    var completed=0;
    for(final term in [query,...EventBroadcastMatcher.fallbackQueries(event)]){
      if(cancelled?.call()==true)break;
      try{
        for(final row in await search(term)){
          if(!AceLiveClient.validHash(row.infohash)||EventBroadcastMatcher.isReplay(row))continue;
          rows.update(row.infohash.toLowerCase(),(old)=>row.status==2?row:old,ifAbsent:()=>row);
        }
        completed++;
      }catch(_){}
      // A generic channel must not terminate event discovery early.
      if(rows.values.any((r)=>EventBroadcastMatcher.matches(event,r)))break;
    }
    if(cancelled?.call()==true)return const EventDiscoveryResult(matches:[],channels:[]);
    if(completed==0)throw StateError('Search unavailable');
    final matches=rows.values.where((r)=>EventBroadcastMatcher.matches(event,r)).toList();
    final channels=rows.values.where((r)=>!EventBroadcastMatcher.matches(event,r)).toList();
    int compare(AceLiveResult a,AceLiveResult b)=>(b.status==2?1:0).compareTo(a.status==2?1:0);
    matches.sort(compare);channels.sort(compare);
    return EventDiscoveryResult(matches:List.unmodifiable(matches),channels:List.unmodifiable(channels.take(30)));
  }
}

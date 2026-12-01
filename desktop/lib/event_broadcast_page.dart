import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ace_live.dart';
import 'ace_runtime.dart';
import 'desktop_style.dart';
import 'sports_catalog.dart';
import 'sports_hub_widgets.dart';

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

class EventBroadcastPage extends StatefulWidget{
  const EventBroadcastPage({super.key,required this.event,this.search,this.ready});
  final SportsEvent event;
  final Future<List<AceLiveResult>> Function(String)? search;
  final Future<AceRuntimeStatus> Function()? ready;
  @override State<EventBroadcastPage> createState()=>_EventBroadcastPageState();
}
class _EventBroadcastPageState extends State<EventBroadcastPage>{
  final _client=AceLiveClient();
  List<AceLiveResult> _results=[],_related=[];
  bool _loading=true,_selecting=false;
  String? _error;
  @override void initState(){super.initState();unawaited(_discover());}
  Future<void> _discover()async{
    if(!mounted)return;
    setState((){_loading=true;_error=null;_results=[];_related=[];});
    try{
      final query=EventBroadcastMatcher.query(widget.event);
      if(query==null)return;
      final status=await (widget.ready??AceRuntime.ensureReady)();
      if(!mounted)return;
      if(status!=AceRuntimeStatus.ready){
        setState(()=>_error='The live network is temporarily unavailable.');
        return;
      }
      final search=widget.search??_client.search;
      final rows=<String,AceLiveResult>{};
      var completed=0;
      Future<void> collect(String term)async{
        try{
          for(final row in await search(term)){
            rows.update(row.infohash,(old)=>row.status==2?row:old,ifAbsent:()=>row);
          }
          completed++;
        }catch(_){}
      }
      await collect(query);
      if(!mounted)return;
      // Shared across sports: exact fixture, then competition, then sport
      // only if no usable results exist. General channels remain unconfirmed.
      if(!rows.values.any((r)=>EventBroadcastMatcher.matches(widget.event,r))){
        final fallback=EventBroadcastMatcher.fallbackQueries(widget.event);
        for(final term in fallback){
          await collect(term);
          if(!mounted)return;
          if(rows.values.any((r)=>!EventBroadcastMatcher.isReplay(r)))break;
        }
      }
      if(!mounted)return;
      if(completed==0)throw StateError('Search unavailable');
      final matches=rows.values.where((row)=>EventBroadcastMatcher.matches(widget.event,row)).toList();
      final related=rows.values.where((row)=>!EventBroadcastMatcher.matches(widget.event,row)&&
        !EventBroadcastMatcher.isReplay(row)).toList();
      int compare(AceLiveResult a,AceLiveResult b)=>(b.status==2?1:0).compareTo(a.status==2?1:0);
      matches.sort(compare);related.sort(compare);
      setState((){_results=matches;_related=matches.isEmpty?related.take(30).toList():[];});
    }catch(_){
      if(mounted)setState(()=>_error='Could not check the live network. Please retry.');
    }finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _play(AceLiveResult result)async{
    if(_selecting)return;
    setState(()=>_selecting=true);
    final allowed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(result.name),
      content:const Text('This peer-to-peer broadcast may upload media to other viewers. Continue only if you have permission to receive and redistribute it. The network title does not verify coverage or rights.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Play')),
      ],
    ));
    if(!mounted)return;
    setState(()=>_selecting=false);
    if(allowed==true)Navigator.pop(context,result);
  }
  Future<void> _official()async{
    try{
      if(await launchUrl(Uri.parse(widget.event.league.watchUrl),mode:LaunchMode.externalApplication))return;
    }catch(_){}
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open the official provider.')));
  }
  @override void dispose(){_client.close();super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Livestream')),
    body:SafeArea(child:Center(child:SingleChildScrollView(
      padding:const EdgeInsets.all(28),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          SportsStatus(widget.event),
          const SizedBox(height:12),
          Text(widget.event.title,style:const TextStyle(fontSize:32,fontWeight:FontWeight.w700)),
          const SizedBox(height:8),
          Text('${widget.event.league.label} · ${sportsTime(context,widget.event)}',style:const TextStyle(color:DesktopStyle.muted)),
          const SizedBox(height:28),
          if(_loading)...[
            const LinearProgressIndicator(),
            const SizedBox(height:16),
            const Text('Finding broadcasts…',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
          ]else if(_results.isEmpty&&_related.isEmpty)...[
            const Icon(Icons.live_tv_outlined,size:48,color:DesktopStyle.muted),
            const SizedBox(height:12),
            Text(_error??'No matching broadcast available right now.',style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
            const SizedBox(height:10),
            const Text('A live score does not guarantee a playable livestream.',style:TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:20),
            OutlinedButton.icon(onPressed:_discover,icon:const Icon(Icons.refresh),label:const Text('Retry')),
          ]else if(_results.isNotEmpty)...[
            const Text('Matching network broadcasts',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
            const SizedBox(height:8),
            const Text('Matches are based on broadcast names. Coverage is not independently confirmed.',style:TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:12),
            for(final result in _results)Card(child:ListTile(
              leading:const Icon(Icons.live_tv),title:Text(result.name),
              subtitle:Text(result.statusLabel),
              trailing:const Icon(Icons.play_arrow),onTap:_selecting?null:()=>_play(result),
            )),
          ],
          if(!_loading&&_related.isNotEmpty)...[
            const SizedBox(height:24),
            Text(_results.isEmpty?'No exact fixture match':'Other network results',
              style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
            const SizedBox(height:8),
            const Text('Related network search results. These channels are not confirmed to carry this event. Select only a broadcast you are permitted to receive and share.',style:TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:12),
            for(final result in _related)Card(child:ListTile(
              leading:const Icon(Icons.live_tv),title:Text(result.name),
              subtitle:Text('Coverage unconfirmed · ${result.statusLabel}'),
              trailing:const Icon(Icons.play_arrow),onTap:_selecting?null:()=>_play(result),
            )),
            const SizedBox(height:12),
            OutlinedButton.icon(onPressed:_discover,icon:const Icon(Icons.refresh),label:const Text('Retry')),
          ],
          const SizedBox(height:24),
          OutlinedButton.icon(onPressed:_official,icon:const Icon(Icons.open_in_new),label:Text(widget.event.league.watchLabel)),
        ],
      )),
    ))),
  );
}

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
  static bool matches(SportsEvent event,AceLiveResult result){
    final title=normalize(result.name);
    final teams=event.homeTeam!=null&&event.awayTeam!=null
      ?[event.homeTeam!,event.awayTeam!]
      :event.title.split(RegExp(r'\s+(?:vs\.?|at)\s+',caseSensitive:false));
    if(teams.length!=2)return false;
    final a=normalize(teams[0]),b=normalize(teams[1]);
    if(a.length<3||b.length<3||a==b)return false;
    if(RegExp(r'\b(replay|highlights|recap|recorded)\b').hasMatch(title))return false;
    return ' $title '.contains(' $a ')&&' $title '.contains(' $b ');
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
  List<AceLiveResult> _results=[];
  bool _loading=true,_selecting=false;
  String? _error;
  @override void initState(){super.initState();unawaited(_discover());}
  Future<void> _discover()async{
    if(!mounted)return;
    setState((){_loading=true;_error=null;_results=[];});
    try{
      final query=EventBroadcastMatcher.query(widget.event);
      if(query==null)return;
      final status=await (widget.ready??AceRuntime.ensureReady)();
      if(!mounted)return;
      if(status!=AceRuntimeStatus.ready){
        setState(()=>_error='The live network is temporarily unavailable.');
        return;
      }
      final rows=await (widget.search??_client.search)(query);
      if(!mounted)return;
      final matches=rows.where((row)=>EventBroadcastMatcher.matches(widget.event,row)).toList();
      matches.sort((a,b)=>(b.status==2?1:0).compareTo(a.status==2?1:0));
      setState(()=>_results=matches);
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
          ]else if(_results.isEmpty)...[
            const Icon(Icons.live_tv_outlined,size:48,color:DesktopStyle.muted),
            const SizedBox(height:12),
            Text(_error??'No matching broadcast available right now.',style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
            const SizedBox(height:10),
            const Text('A live score does not guarantee a playable livestream.',style:TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:20),
            OutlinedButton.icon(onPressed:_discover,icon:const Icon(Icons.refresh),label:const Text('Retry')),
          ]else...[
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
          const SizedBox(height:24),
          OutlinedButton.icon(onPressed:_official,icon:const Icon(Icons.open_in_new),label:Text(widget.event.league.watchLabel)),
        ],
      )),
    ))),
  );
}

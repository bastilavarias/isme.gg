import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'live_p2p_notice.dart';
import 'ace_live.dart';
import 'ace_runtime.dart';
import 'desktop_style.dart';
import 'sports_catalog.dart';

import 'event_broadcast_discovery.dart';
export 'event_broadcast_discovery.dart';

class EventBroadcastPanel extends StatefulWidget{
  const EventBroadcastPanel({super.key,required this.event,required this.onSelected,this.search,this.ready,this.prefs,this.broadcasterLabels=const []});
  final List<String> broadcasterLabels;
  final ValueChanged<AceLiveResult> onSelected;
  final SharedPreferences? prefs;
  final SportsEvent event;
  final Future<List<AceLiveResult>> Function(String)? search;
  final Future<AceRuntimeStatus> Function()? ready;
  @override State<EventBroadcastPanel> createState()=>_EventBroadcastPanelState();
}
class _EventBroadcastPanelState extends State<EventBroadcastPanel>{
  final _client=AceLiveClient();
  late final _query=TextEditingController(text:EventBroadcastMatcher.query(widget.event)??'');
  bool _manual=false;
  List<AceLiveResult> _results=[],_related=[];
  bool _loading=true,_selecting=false,_showChannels=false;
  String? _error;
  @override void initState(){super.initState();unawaited(_discover());}
  Future<void> _discover({bool manual=false})async{
    if(!mounted)return;
    final query=manual?_query.text.trim():EventBroadcastMatcher.query(widget.event);
    if(manual&&(query==null||query.isEmpty||query.length>120||_loading||_selecting))return;
    setState((){_loading=true;_error=null;_results=[];_related=[];_showChannels=false;_manual=manual;});
    try{
      if(query==null)return;
      final status=await (widget.ready??AceRuntime.ensureReady)();
      if(!mounted)return;
      if(status!=AceRuntimeStatus.ready){
        setState(()=>_error='The live network is temporarily unavailable.');
        return;
      }
      final search=widget.search??_client.search;
      if(manual){
        // Use the existing general search API exactly as requested, without
        // interpreting the query or claiming the results cover this event.
        final results=await search(query);
        final distinct=<String,AceLiveResult>{};
        for(final row in results){
          if(AceLiveClient.validHash(row.infohash))distinct.putIfAbsent(row.infohash.toLowerCase(),()=>row);
        }
        if(mounted)setState((){
          _related=distinct.values.toList(growable:false);
          _showChannels=_related.isNotEmpty;
        });
        return;
      }
      final result=await EventBroadcastDiscovery(search).discover(
        widget.event,cancelled:()=>!mounted);
      if(mounted)setState((){
        _results=result.matches;
        _related=result.channels;
      });
    }catch(_){
      if(mounted)setState(()=>_error='Could not check the live network. Please retry.');
    }finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _play(AceLiveResult result)async{
    if(_selecting)return;
    setState(()=>_selecting=true);
    await acknowledgeLiveP2p(widget.prefs);
    if(mounted){widget.onSelected(result);if(mounted)setState(()=>_selecting=false);}
  }
  Widget _broadcast(AceLiveResult result,{bool related=false})=>Card(child:ListTile(
    leading:const Icon(Icons.live_tv),title:Text(result.name),
    subtitle:Text(related?'Coverage unconfirmed · ${result.statusLabel}':result.statusLabel),
    trailing:liveP2pAcknowledged(widget.prefs)?const Icon(Icons.play_arrow):
      TextButton.icon(onPressed:_selecting?null:()=>_play(result),
        icon:const Icon(Icons.play_arrow),label:const Text('Play & enable P2P')),
    onTap:_selecting||!liveP2pAcknowledged(widget.prefs)?null:()=>_play(result),
  ));
  @override void dispose(){_query.dispose();_client.close();super.dispose();}
  @override Widget build(BuildContext context)=>Material(color:Colors.black,child:SafeArea(child:Center(child:SingleChildScrollView(
      padding:const EdgeInsets.all(28),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Search broadcasts',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
          const SizedBox(height:12),
          Row(children:[
            Expanded(child:TextField(controller:_query,enabled:!_loading&&!_selecting,maxLength:120,
              onSubmitted:(_)=>unawaited(_discover(manual:true)),
              decoration:const InputDecoration(labelText:'Broadcast name',counterText:'',prefixIcon:Icon(Icons.search)))),
            const SizedBox(width:10),
            FilledButton(onPressed:_loading||_selecting?null:()=>unawaited(_discover(manual:true)),child:const Text('Search')),
          ]),
          if(widget.broadcasterLabels.isNotEmpty)...[
            const SizedBox(height:12),
            Text('Scheduled broadcasters: ${widget.broadcasterLabels.join(' · ')}',
              maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(color:DesktopStyle.muted,fontSize:12)),
            const Text('Schedule metadata only; availability varies by region.',style:TextStyle(color:DesktopStyle.muted,fontSize:11)),
          ],
          const SizedBox(height:20),

          if(!_loading&&(_results.isNotEmpty||(_showChannels&&_related.isNotEmpty))&&!liveP2pAcknowledged(widget.prefs))const LiveP2pNotice(),
          if(_loading)...[
            const LinearProgressIndicator(),
            const SizedBox(height:16),
            const Text('Finding broadcasts…',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
          ]else if(_results.isEmpty&&!_showChannels)...[
            const Icon(Icons.live_tv_outlined,size:48,color:DesktopStyle.muted),
            const SizedBox(height:12),
            Text(_error??(_manual?'No broadcasts returned for this search.':'No matching broadcast available right now.'),style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
            const SizedBox(height:10),
            if(!_manual)const Text('No game-specific broadcast was found. General channels may be showing other programs.',style:TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:20),
            OutlinedButton.icon(onPressed:()=>unawaited(_discover(manual:_manual)),icon:const Icon(Icons.refresh),label:const Text('Retry')),
          ]else if(_results.isNotEmpty)...[
            const Text('Matching network broadcasts',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
            const SizedBox(height:8),
            const Text('Matches are based on broadcast names. Coverage is not independently confirmed.',style:TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:12),
            for(final result in _results)_broadcast(result),
          ],
          if(!_loading&&_related.isNotEmpty&&!_showChannels)...[
            const SizedBox(height:12),
            TextButton.icon(onPressed:()=>setState(()=>_showChannels=true),icon:const Icon(Icons.live_tv),label:const Text('Browse other channels')),
          ],
          if(!_loading&&_showChannels&&_related.isNotEmpty)...[
            const SizedBox(height:24),
            Text(_manual?'Search results':'Other live channels',
              style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
            const SizedBox(height:8),
            Text(_manual?'Search results do not confirm event coverage.':'These are general channels, not identified broadcasts of this fixture.',style:const TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:12),
            for(final result in _related)_broadcast(result,related:true),
            const SizedBox(height:12),
            OutlinedButton.icon(onPressed:()=>unawaited(_discover(manual:_manual)),icon:const Icon(Icons.refresh),label:const Text('Retry')),
          ],
        ],
      )),
    ))));
}

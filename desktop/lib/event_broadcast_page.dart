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
  const EventBroadcastPanel({super.key,required this.event,required this.onSelected,this.search,this.ready,this.prefs});
  final ValueChanged<AceLiveResult> onSelected;
  final SharedPreferences? prefs;
  final SportsEvent event;
  final Future<List<AceLiveResult>> Function(String)? search;
  final Future<AceRuntimeStatus> Function()? ready;
  @override State<EventBroadcastPanel> createState()=>_EventBroadcastPanelState();
}
class _EventBroadcastPanelState extends State<EventBroadcastPanel>{
  final _client=AceLiveClient();
  List<AceLiveResult> _results=[],_related=[];
  bool _loading=true,_selecting=false,_showChannels=false;
  String? _error;
  @override void initState(){super.initState();unawaited(_discover());}
  Future<void> _discover()async{
    if(!mounted)return;
    setState((){_loading=true;_error=null;_results=[];_related=[];_showChannels=false;});
    try{
      final query=EventBroadcastMatcher.query(widget.event);
      if(query==null)return;
      final status=await (widget.ready??AceRuntime.ensureReady)();
      if(!mounted)return;
      if(status!=AceRuntimeStatus.ready){
        setState(()=>_error='The live network is temporarily unavailable.');
        return;
      }
      final result=await EventBroadcastDiscovery(widget.search??_client.search).discover(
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
  @override void dispose(){_client.close();super.dispose();}
  @override Widget build(BuildContext context)=>Material(color:Colors.black,child:SafeArea(child:Center(child:SingleChildScrollView(
      padding:const EdgeInsets.all(28),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[

          if(!_loading&&(_results.isNotEmpty||(_showChannels&&_related.isNotEmpty))&&!liveP2pAcknowledged(widget.prefs))const LiveP2pNotice(),
          if(_loading)...[
            const LinearProgressIndicator(),
            const SizedBox(height:16),
            const Text('Finding broadcasts…',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
          ]else if(_results.isEmpty&&!_showChannels)...[
            const Icon(Icons.live_tv_outlined,size:48,color:DesktopStyle.muted),
            const SizedBox(height:12),
            Text(_error??'No matching broadcast available right now.',style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
            const SizedBox(height:10),
            const Text('No game-specific broadcast was found. General channels may be showing other programs.',style:TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:20),
            OutlinedButton.icon(onPressed:_discover,icon:const Icon(Icons.refresh),label:const Text('Retry')),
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
            Text('Other live channels',
              style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
            const SizedBox(height:8),
            const Text('These are general channels, not identified broadcasts of this fixture.',style:TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:12),
            for(final result in _related)_broadcast(result,related:true),
            const SizedBox(height:12),
            OutlinedButton.icon(onPressed:_discover,icon:const Icon(Icons.refresh),label:const Text('Retry')),
          ],
        ],
      )),
    ))));
}

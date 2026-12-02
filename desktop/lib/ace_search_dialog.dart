import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'live_p2p_notice.dart';
import 'ace_live.dart';
import 'ace_runtime.dart';

class AceSearchDialog extends StatelessWidget {
  const AceSearchDialog({super.key,this.prefs});
  final SharedPreferences? prefs;
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Search live network'),
    content:SizedBox(width:600,height:420,child:SingleChildScrollView(
      child:AceSearchPanel(prefs:prefs,onSelected:(result)=>Navigator.pop(context,result)))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  );
}

/// Same general network search and consent flow, usable inside Discover.
class AceSearchPanel extends StatefulWidget {
  const AceSearchPanel({super.key,this.prefs,required this.onSelected});
  final SharedPreferences? prefs;
  final ValueChanged<AceLiveResult> onSelected;
  @override State<AceSearchPanel> createState()=>_AceSearchPanelState();
}
class _AceSearchPanelState extends State<AceSearchPanel>{
  final _client=AceLiveClient();
  final _query=TextEditingController();
  List<AceLiveResult> _results=[];
  bool _busy=false,_searched=false,_selecting=false;
  String? _error;

  Future<void> _search()async{
    if(_busy||_query.text.trim().isEmpty)return;
    setState((){_busy=true;_error=null;_results=[];_searched=true;});
    try{
      final status=await AceRuntime.ensureReady();
      if(!mounted)return;
      if(status!=AceRuntimeStatus.ready){
        setState(()=>_error='The live network is unavailable on this device. Restart isme.gg and try again.');
        return;
      }
      final results=await _client.search(_query.text);
      if(mounted)setState(()=>_results=results);
    }catch(_){
      if(mounted)setState(()=>_error='Live search is temporarily unavailable. Please try again.');
    }finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _select(AceLiveResult result)async{
    if(_selecting)return;
    setState(()=>_selecting=true);
    await acknowledgeLiveP2p(widget.prefs);
    if(!mounted)return;
    setState(()=>_selecting=false);
    widget.onSelected(result);
  }
  @override void dispose(){_client.close();_query.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Search by broadcast name. Channel results do not confirm event coverage.'),
      const SizedBox(height:12),
      Row(children:[
        Expanded(child:TextField(controller:_query,maxLength:120,enabled:!_busy,
          onSubmitted:(_)=>_search(),decoration:const InputDecoration(
            prefixIcon:Icon(Icons.search),labelText:'Broadcast name',counterText:''))),
        const SizedBox(width:8),
        FilledButton(onPressed:_busy?null:_search,child:const Text('Search')),
      ]),
      const SizedBox(height:12),
      if(_busy)const LinearProgressIndicator(),
      if(_error!=null)Text(_error!),
      if(_searched&&!_busy&&_error==null&&_results.isEmpty)const Text('No matching broadcasts returned.'),
      if(_results.isNotEmpty&&!liveP2pAcknowledged(widget.prefs))const LiveP2pNotice(),
      for(final result in _results)ListTile(title:Text(result.name),subtitle:Text([result.statusLabel,if(result.identityLabel.isNotEmpty)result.identityLabel].join(' · ')),
        leading:const Icon(Icons.live_tv),
        trailing:liveP2pAcknowledged(widget.prefs)?const Icon(Icons.play_arrow):
          TextButton.icon(onPressed:_selecting?null:()=>_select(result),
            icon:const Icon(Icons.play_arrow),label:const Text('Play & enable P2P')),
        onTap:_selecting||!liveP2pAcknowledged(widget.prefs)?null:()=>_select(result)),
    ],
  );
}

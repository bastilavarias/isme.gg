import 'package:flutter/material.dart';
import 'ace_live.dart';
import 'ace_runtime.dart';
import 'package:url_launcher/url_launcher.dart';

class AceSearchDialog extends StatefulWidget {
  const AceSearchDialog({super.key});
  @override State<AceSearchDialog> createState()=>_AceSearchDialogState();
}

class _AceSearchDialogState extends State<AceSearchDialog>{
  final _client=AceLiveClient();
  final _query=TextEditingController();
  List<AceLiveResult> _results=[];
  bool _busy=false,_searched=false,_missingEngine=false;
  String? _error;

  Future<void> _search()async{
    if(_busy||_query.text.trim().isEmpty)return;
    setState((){_busy=true;_error=null;_results=[];_searched=true;_missingEngine=false;});
    try{
      final status=await AceRuntime.ensureReady();
      if(!mounted)return;
      if(status!=AceRuntimeStatus.ready){
        setState((){
          _missingEngine=status==AceRuntimeStatus.missing;
          _error=switch(status){
            AceRuntimeStatus.missing=>'The local Ace Stream runtime is missing. Run setupdesktop.ps1 to prepare the portable engine, then retry.',
            AceRuntimeStatus.failed=>'The Ace Stream runtime did not become healthy on port 6878. Check the local runtime, dependencies and port conflicts, then retry.',
            _=>'The local Ace Stream engine is not reachable.',
          };
        });
        return;
      }
      final results=await _client.search(_query.text);
      if(mounted)setState(()=>_results=results);
    }catch(_){
      if(mounted)setState(()=>_error='The engine port responded, but the search API failed. Check engine version, network connectivity and search availability.');
    }finally{if(mounted)setState(()=>_busy=false);}
  }

  Future<void> _select(AceLiveResult result)async{
    final allowed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(result.name),
      content:const Text('This uses a peer-to-peer network and may upload media to other viewers. Only continue for broadcasts you have permission to receive and redistribute. Search results do not establish broadcast rights.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Play permitted broadcast')),
      ],
    ));
    if(mounted&&allowed==true)Navigator.pop(context,result);
  }

  @override void dispose(){_client.close();_query.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Search live network'),
    content:SizedBox(width:600,height:420,child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Search the local Ace Stream engine for broadcasts. No publisher URL is required.'),
        const SizedBox(height:12),
        Row(children:[
          Expanded(child:TextField(controller:_query,maxLength:120,enabled:!_busy,
            onSubmitted:(_)=>_search(),decoration:const InputDecoration(labelText:'Broadcast name',counterText:''))),
          const SizedBox(width:8),
          FilledButton(onPressed:_busy?null:_search,child:const Text('Search')),
        ]),
        const SizedBox(height:12),
        if(_busy)const LinearProgressIndicator(),
        if(_error!=null)Text(_error!),
        if(_missingEngine)OutlinedButton.icon(
          onPressed:()async{
            try{
              if(await launchUrl(Uri.parse('https://acestream.org/'),mode:LaunchMode.externalApplication))return;
            }catch(_){}
            if(mounted)setState(()=>_error='Open https://acestream.org/ in your browser to install the official engine.');
          },
          icon:const Icon(Icons.download),label:const Text('Get official Ace Stream Engine')),

        if(_searched&&!_busy&&_error==null&&_results.isEmpty)const Text('No matching broadcasts returned.'),
        Expanded(child:ListView.builder(itemCount:_results.length,itemBuilder:(context,index){
          final result=_results[index];
          return ListTile(title:Text(result.name),subtitle:Text(result.statusLabel),
            trailing:const Icon(Icons.play_arrow),onTap:()=>_select(result));
        })),
      ],
    )),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  );
}

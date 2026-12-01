import 'package:flutter/material.dart';
import 'ace_live.dart';
import 'ace_runtime.dart';

class AceSearchDialog extends StatefulWidget {
  const AceSearchDialog({super.key});
  @override State<AceSearchDialog> createState()=>_AceSearchDialogState();
}

class _AceSearchDialogState extends State<AceSearchDialog>{
  final _client=AceLiveClient();
  final _query=TextEditingController();
  List<AceLiveResult> _results=[];
  bool _busy=false,_searched=false;
  String? _error;

  Future<void> _search()async{
    if(_busy||_query.text.trim().isEmpty)return;
    setState((){_busy=true;_error=null;_results=[];_searched=true;});
    try{
      final status=await AceRuntime.ensureReady();
      if(!mounted)return;
      if(status!=AceRuntimeStatus.ready){
        debugPrint('Live runtime unavailable: $status');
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
        const Text('Discover available broadcasts on the live network.'),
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

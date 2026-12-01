import 'package:flutter/material.dart';
import 'live_sources.dart';
import 'sports_catalog.dart';

class EventSourcesDialog extends StatefulWidget {
  const EventSourcesDialog({super.key,required this.event,required this.local,required this.resolver});
  final SportsEvent event;
  final LocalLiveFeedProvider local;
  final LiveSourceResolver resolver;
  @override State<EventSourcesDialog> createState()=>_EventSourcesDialogState();
}

class _EventSourcesDialogState extends State<EventSourcesDialog>{
  late Future<List<LiveFeed>> _sources=widget.resolver.sources(widget.event.id);
  bool _busy=false;
  String? _error;
  Future<void> _add()async{
    final feed=await showDialog<LiveFeed>(context:context,builder:(_)=>const _AddFeedDialog());
    if(!mounted||feed==null)return;
    try{
      widget.local.add(widget.event.id,feed);
      setState((){_sources=widget.resolver.sources(widget.event.id);_error=null;});
    }catch(_){setState(()=>_error='Could not add source. Maximum 12 unique sources per event.');}
  }
  Future<void> _play(List<LiveFeed> candidates)async{
    if(_busy)return;
    setState((){_busy=true;_error=null;});
    final feed=await widget.resolver.firstAvailable(candidates);
    if(!mounted)return;
    if(feed!=null){Navigator.pop(context,feed);return;}
    setState((){_busy=false;_error='No compatible manifest responded. Check the provider or choose another source.';});
  }
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.event.title),
    content:SizedBox(width:560,child:SingleChildScrollView(child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        Text('${widget.event.league.label} · ${widget.event.statusLabel}'),
        const SizedBox(height:12),
        const Text('Select a source for native playback. Configured sources are kept only while this sports page is open.'),
        const SizedBox(height:16),
        FutureBuilder<List<LiveFeed>>(future:_sources,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
          final feeds=snapshot.data??[];
          if(feeds.isEmpty)return const Text('No in-app sources configured for this event.');
          return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            FilledButton.icon(onPressed:_busy?null:()=>_play(feeds),
              icon:const Icon(Icons.play_arrow),label:const Text('Auto select available source')),
            const SizedBox(height:8),
            for(final feed in feeds)ListTile(
              contentPadding:EdgeInsets.zero,
              leading:const Icon(Icons.live_tv),
              title:Text(feed.label),
              subtitle:Text(feed.protocol==LiveProtocol.hls?'HLS · Direct':'MPEG-DASH · Direct'),
              onTap:_busy?null:()=>_play([feed]),
              trailing:!widget.local.contains(widget.event.id,feed.uri)?const Icon(Icons.cloud_outlined):IconButton(tooltip:'Remove local source',icon:const Icon(Icons.delete_outline),
                onPressed:_busy?null:(){
                  widget.local.remove(widget.event.id,feed.uri);
                  setState(()=>_sources=widget.resolver.sources(widget.event.id));
                }),
            ),
          ]);
        }),
        if(_busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
        if(_error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(_error!)),
      ],
    ))),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close')),
      OutlinedButton.icon(onPressed:_busy?null:_add,icon:const Icon(Icons.add),label:const Text('Add source')),
    ],
  );
}

class _AddFeedDialog extends StatefulWidget{
  const _AddFeedDialog();
  @override State<_AddFeedDialog> createState()=>_AddFeedDialogState();
}
class _AddFeedDialogState extends State<_AddFeedDialog>{
  final _label=TextEditingController();
  final _url=TextEditingController();
  LiveProtocol _protocol=LiveProtocol.hls;
  bool _permission=false;
  String? _error;
  @override void dispose(){_label.dispose();_url.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Add event source'),
    content:SizedBox(width:480,child:SingleChildScrollView(child:Column(
      mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        TextField(controller:_label,maxLength:80,decoration:const InputDecoration(labelText:'Source name')),
        DropdownButton<LiveProtocol>(value:_protocol,items:[
          const DropdownMenuItem(value:LiveProtocol.hls,child:Text('HLS')),
          const DropdownMenuItem(value:LiveProtocol.dash,child:Text('MPEG-DASH')),
        ],onChanged:(value){if(value!=null)setState(()=>_protocol=value);}),
        TextField(controller:_url,decoration:InputDecoration(labelText:'HTTPS manifest URL',errorText:_error)),
        CheckboxListTile(value:_permission,onChanged:(value)=>setState(()=>_permission=value??false),
          title:const Text('This provider permits native playback.'),controlAffinity:ListTileControlAffinity.leading),
      ],
    ))),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:!_permission?null:(){
        final feed=LiveFeed.parse(_label.text,_url.text,_protocol);
        if(feed==null){setState(()=>_error='Enter a source name and a matching HTTPS manifest.');return;}
        Navigator.pop(context,feed);
      },child:const Text('Add')),
    ],
  );
}

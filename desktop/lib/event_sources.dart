import 'package:flutter/material.dart';
import 'live_sources.dart';
import 'sports_catalog.dart';

/// Read-only source selection for app-managed event feeds. No source entry,
/// credentials or publisher configuration is exposed to viewers.
class EventSourcesDialog extends StatefulWidget {
  const EventSourcesDialog({super.key,required this.event,required this.resolver});
  final SportsEvent event;
  final LiveSourceResolver resolver;

  @override State<EventSourcesDialog> createState()=>_EventSourcesDialogState();
}

class _EventSourcesDialogState extends State<EventSourcesDialog>{
  late final Future<List<LiveFeed>> _sources=widget.resolver.sources(widget.event.id);
  bool _busy=false;
  String? _error;

  Future<void> _play(List<LiveFeed> candidates)async{
    if(_busy)return;
    setState((){_busy=true;_error=null;});
    LiveFeed? feed;
    try{feed=await widget.resolver.firstAvailable(candidates);}catch(_){}
    if(!mounted)return;
    if(feed!=null){Navigator.pop(context,feed);return;}
    setState((){_busy=false;_error='No available broadcast. Please try again later.';});
  }

  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.event.title),
    content:SizedBox(width:560,child:SingleChildScrollView(child:Column(
      mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${widget.event.league.label} · ${widget.event.statusLabel}'),
        const SizedBox(height:16),
        FutureBuilder<List<LiveFeed>>(future:_sources,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
          final feeds=snapshot.data??const <LiveFeed>[];
          if(feeds.isEmpty)return const Text('No available broadcast. Please try again later.');
          return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            FilledButton.icon(onPressed:_busy?null:()=>_play(feeds),icon:const Icon(Icons.play_arrow),
              label:const Text('Play available broadcast')),
            for(final feed in feeds)ListTile(
              leading:const Icon(Icons.live_tv),title:Text(feed.label),
              onTap:_busy?null:()=>_play([feed])),
          ]);
        }),
        if(_busy)const LinearProgressIndicator(),
        if(_error!=null)Text(_error!),
      ],
    ))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  );
}

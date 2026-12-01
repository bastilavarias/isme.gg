import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'desktop_style.dart';
import 'sports_catalog.dart';
import 'live_sources.dart';
import 'event_sources.dart';
import 'live_publisher.dart';

class SportsBrowse extends StatefulWidget {
  const SportsBrowse({super.key,this.catalog,this.onPlaySource});
  final SportsCatalog? catalog;
  final ValueChanged<LiveFeed>? onPlaySource;
  @override State<SportsBrowse> createState()=>_SportsBrowseState();
}
class _SportsBrowseState extends State<SportsBrowse>{
  late final SportsCatalog _catalog=widget.catalog??SportsCatalog();
  final _local=LocalLiveFeedProvider();
  final _publisher=PublisherDirectory();
  late final _resolver=LiveSourceResolver([_publisher,_local]);
  bool _loadingDirectory=false;
  SportLeague _league=SportLeague.nba;
  late Future<List<SportsEvent>> _events;
  DateTime? _lastRefresh;
  @override void initState(){super.initState();_events=_catalog.load(_league);}
  @override void dispose(){if(widget.catalog==null)_catalog.close();_publisher.close();_resolver.close();super.dispose();}
  Future<void> _openSources(SportsEvent event)async{
    final feed=await showDialog<LiveFeed>(context:context,builder:(_)=>EventSourcesDialog(event:event,local:_local,resolver:_resolver));
    if(mounted&&feed!=null)widget.onPlaySource?.call(feed);
  }
  Future<void> _configurePublisher()async{
    var input=_publisher.endpoint?.toString()??'';
    final endpoint=await showDialog<Uri>(context:context,builder:(dialogContext)=>AlertDialog(
      title:const Text('Publisher directory'),
      content:SizedBox(width:520,child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('Enter a trusted publisher’s HTTPS directory URL. This imports feeds explicitly published for third-party native playback.'),
        TextFormField(initialValue:input,onChanged:(value)=>input=value,decoration:const InputDecoration(labelText:'HTTPS directory URL')),
      ])),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Cancel')),
        FilledButton(onPressed:(){
          final endpoint=PublisherDirectory.parseEndpoint(input);
          if(endpoint==null){
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Enter a valid HTTPS directory URL.')));
            return;
          }
          Navigator.pop(dialogContext,endpoint);
        },child:const Text('Connect')),
      ],
    )));
    if(!mounted||endpoint==null)return;
    setState(()=>_loadingDirectory=true);
    try{
      await _publisher.load(endpoint);
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Loaded ${_publisher.count} active broadcasts.')));
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Publisher directory unavailable or invalid. Existing directory retained.')));
    }finally{if(mounted)setState(()=>_loadingDirectory=false);}
  }
  Future<void> _joinContent()async{
    var input='';
    final id=await showDialog<String>(context:context,builder:(dialogContext)=>AlertDialog(
      title:const Text('Open live content ID'),
      content:TextField(onChanged:(value)=>input=value,decoration:const InputDecoration(labelText:'Publisher content ID')),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialogContext,input.trim()),child:const Text('Open')),
      ],
    ));
    if(!mounted||id==null||id.isEmpty)return;
    setState(()=>_loadingDirectory=true);
    try{
      final candidates=await _publisher.content(id);
      final feed=await _resolver.firstAvailable(candidates);
      if(!mounted)return;
      if(feed!=null){widget.onPlaySource?.call(feed);}
      else{ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('No active playable broadcast for that content ID.')));}
    }finally{if(mounted)setState(()=>_loadingDirectory=false);}
  }
  void _select(SportLeague league){
    if(league==_league)return;
    setState((){_league=league;_events=_catalog.load(league);});
  }
  void _refresh(){
    final now=DateTime.now();
    if(_lastRefresh!=null&&now.difference(_lastRefresh!)<const Duration(seconds:15))return;
    _lastRefresh=now;
    setState(()=>_events=_catalog.load(_league,refresh:true));
  }
  Future<void> _watch(String url)async{
    try{if(await launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication))return;}catch(_){}
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open the official viewing page.')));
  }
  @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('Sports events',style:TextStyle(fontSize:22,fontWeight:FontWeight.w600)),
    if(widget.onPlaySource!=null)...[
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:_loadingDirectory?null:_configurePublisher,icon:const Icon(Icons.public),
          label:Text(_publisher.endpoint==null?'Connect publisher':'Change publisher')),
        OutlinedButton.icon(onPressed:_loadingDirectory||_publisher.endpoint==null?null:_joinContent,
          icon:const Icon(Icons.key),label:const Text('Open content ID')),
        if(_publisher.endpoint!=null)TextButton(onPressed:_loadingDirectory?null:()=>setState(_publisher.clear),
          child:const Text('Disconnect publisher')),
      ]),
      if(_loadingDirectory)const LinearProgressIndicator(),
      if(_publisher.endpoint!=null)Text('${_publisher.count} active published broadcasts',style:const TextStyle(color:DesktopStyle.muted)),
    ],
    const SizedBox(height:12),
    Wrap(spacing:8,runSpacing:8,children:[
      for(final league in SportLeague.values)
        ChoiceChip(label:Text('${league.sport} · ${league.label}'),selected:_league==league,onSelected:(_)=>_select(league)),
    ]),
    const SizedBox(height:16),
    Row(children:[
      Expanded(child:Text('${_league.label} events',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w600))),
      IconButton(onPressed:_refresh,tooltip:'Refresh schedule',icon:const Icon(Icons.refresh)),
    ]),
    const Text('Today (UTC) and next available event · TheSportsDB · times shown locally',style:TextStyle(color:DesktopStyle.muted)),
    const SizedBox(height:12),
    FutureBuilder<List<SportsEvent>>(future:_events,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
      if(snapshot.hasError)return const Padding(padding:EdgeInsets.symmetric(vertical:16),child:Text('Schedule unavailable. Refresh to retry.'));
      final events=snapshot.data??[];
      if(events.isEmpty)return const Padding(padding:EdgeInsets.symmetric(vertical:16),child:Text('No events returned for this league.'));
      return Column(children:[
        for(final event in events)Padding(padding:const EdgeInsets.only(bottom:8),child:Card(child:ListTile(
          leading:const Icon(Icons.event),
          onTap:widget.onPlaySource==null?null:()=>_openSources(event),
          title:Text(event.title),
          subtitle:Text('${event.start==null?'Time unconfirmed':MaterialLocalizations.of(context).formatFullDate(event.start!)+' · '+TimeOfDay.fromDateTime(event.start!).format(context)}\n${event.statusLabel} · Select event for sources'),
          isThreeLine:true,
          trailing:IconButton(tooltip:'Official viewing options',icon:const Icon(Icons.open_in_new),onPressed:()=>_watch(event.league.watchUrl)),
        ))),
      ]);
    }),
    const SizedBox(height:12),
    Wrap(spacing:8,runSpacing:8,children:[
      OutlinedButton.icon(onPressed:()=>_watch(_league.watchUrl),icon:const Icon(Icons.open_in_new),label:Text(_league.watchLabel)),
      OutlinedButton.icon(onPressed:()=>_watch('https://www.youtube.com/channel/UCXDG9ue-emCN8Ad3h7lERqQ/streams'),icon:const Icon(Icons.open_in_new),label:const Text('One Sports PH live channel')),
      OutlinedButton.icon(onPressed:()=>_watch('https://www.redbull.com/ph-en/'),icon:const Icon(Icons.open_in_new),label:const Text('Red Bull TV')),
    ]),
    const SizedBox(height:8),
    const Text('Official viewing options open in your browser. Live coverage, region restrictions and subscriptions depend on provider.',style:TextStyle(color:DesktopStyle.muted)),
  ]);
}

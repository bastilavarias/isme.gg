import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'desktop_style.dart';
import 'sports_catalog.dart';
import 'live_sources.dart';
import 'event_sources.dart';
import 'live_directory_registry.dart';

class SportsBrowse extends StatefulWidget {
  const SportsBrowse({super.key,this.catalog,this.onPlaySource,this.prefs,this.registry});
  final SharedPreferences? prefs;
  final LiveDirectoryRegistry? registry;
  final SportsCatalog? catalog;
  final ValueChanged<LiveFeed>? onPlaySource;
  @override State<SportsBrowse> createState()=>_SportsBrowseState();
}
class _SportsBrowseState extends State<SportsBrowse>{
  late final SportsCatalog _catalog=widget.catalog??SportsCatalog();
  final _local=LocalLiveFeedProvider();
  late final _registry=widget.registry??LiveDirectoryRegistry(prefs:widget.prefs);
  late final _resolver=LiveSourceResolver([_registry,_local]);
  bool _loadingDirectory=false,_resolving=false;
  Timer? _directoryTimer;
  SportLeague _league=SportLeague.nba;
  late Future<List<SportsEvent>> _events;
  DateTime? _lastRefresh;
  @override void initState(){
    super.initState();
    _events=_catalog.load(_league);
    if(widget.onPlaySource!=null&&_registry.endpoints.isNotEmpty){
      unawaited(_refreshDirectories());
      _scheduleDirectoryRefresh();
    }
  }
  @override void dispose(){
    _directoryTimer?.cancel();
    if(widget.catalog==null)_catalog.close();
    if(widget.registry==null)_registry.close();
    _resolver.close();
    super.dispose();
  }
  void _scheduleDirectoryRefresh(){
    _directoryTimer?.cancel();
    if(_registry.endpoints.isNotEmpty){
      _directoryTimer=Timer.periodic(const Duration(minutes:1),(_)=>unawaited(_refreshDirectories()));
    }
  }
  Future<void> _refreshDirectories()async{
    if(!mounted||_loadingDirectory||_registry.endpoints.isEmpty)return;
    setState(()=>_loadingDirectory=true);
    try{await _registry.refresh();}
    finally{if(mounted)setState(()=>_loadingDirectory=false);}
  }
  Future<void> _openSources(SportsEvent event,{bool automatic=false})async{
    if(_resolving)return;
    if(automatic){
      setState(()=>_resolving=true);
      LiveFeed? feed;
      try{
        if(_registry.endpoints.isNotEmpty)await _registry.refresh();
        if(!mounted)return;
        final candidates=await _resolver.sources(event.id);
        if(!mounted)return;
        feed=await _resolver.firstAvailable(candidates);
      }finally{if(mounted)setState(()=>_resolving=false);}
      if(!mounted)return;
      if(feed!=null){widget.onPlaySource?.call(feed);return;}
    }
    final feed=await showDialog<LiveFeed>(
      context:context,builder:(_)=>EventSourcesDialog(event:event,local:_local,resolver:_resolver));
    if(mounted&&feed!=null)widget.onPlaySource?.call(feed);
  }
  Future<void> _configurePublisher()async{
    var input=_registry.endpoints.join('\n');
    String? error;
    final endpoints=await showDialog<List<Uri>>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
        title:const Text('Advanced livestream settings'),
        content:SizedBox(width:520,child:SingleChildScrollView(child:Column(
          mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Trusted public publisher directories, one HTTPS URL per line. They load automatically and refresh every minute while Livestream is open.'),
            const SizedBox(height:12),
            TextFormField(initialValue:input,onChanged:(value)=>input=value,maxLines:5,
              decoration:InputDecoration(labelText:'Publisher directory URLs',errorText:error)),
            const SizedBox(height:8),
            const Text('Leave empty to disable directories. Private signed URLs are not saved.'),
          ],
        ))),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Cancel')),
          FilledButton(onPressed:(){
            final lines=input.split('\n').map((s)=>s.trim()).where((s)=>s.isNotEmpty).toSet();
            final valid=LiveDirectoryRegistry.normalize(lines);
            if(lines.length>8||valid.length!=lines.length){
              update(()=>error='Enter up to eight distinct public HTTPS URLs without query strings.');
              return;
            }
            Navigator.pop(dialogContext,valid);
          },child:const Text('Save')),
        ],
      )),
    );
    if(!mounted||endpoints==null)return;
    try{
      await _registry.configure(endpoints);
      if(!mounted)return;
      setState((){});
      _scheduleDirectoryRefresh();
      await _refreshDirectories();
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save livestream settings.')));
    }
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
    setState(()=>_resolving=true);
    try{
      await _registry.refresh();
      final candidates=await _registry.content(id);
      final feed=await _resolver.firstAvailable(candidates);
      if(!mounted)return;
      if(feed!=null){widget.onPlaySource?.call(feed);}
      else{ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('No unique active playable broadcast for that content ID.')));}
    }finally{if(mounted)setState(()=>_resolving=false);}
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
    unawaited(_refreshDirectories());
  }
  Future<void> _watch(String url)async{
    try{if(await launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication))return;}catch(_){}
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open the official viewing page.')));
  }
  @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[
      const Expanded(child:Text('Sports events',style:TextStyle(fontSize:22,fontWeight:FontWeight.w600))),
      if(widget.onPlaySource!=null)IconButton(
        tooltip:'Advanced livestream settings',
        onPressed:_loadingDirectory||_resolving?null:_configurePublisher,icon:const Icon(Icons.settings_outlined)),
      if(widget.onPlaySource!=null&&_registry.endpoints.isNotEmpty)IconButton(
        tooltip:'Open content ID',onPressed:_resolving?null:_joinContent,icon:const Icon(Icons.key)),
    ]),
    if(widget.onPlaySource!=null)...[
      if(_loadingDirectory||_resolving)const LinearProgressIndicator(),
      if(_registry.endpoints.isEmpty)
        const Text('Schedules available. No broadcast provider configured.',style:TextStyle(color:DesktopStyle.muted))
      else Text('${_registry.count} active published broadcasts'
        '${_registry.failures>0?' · ${_registry.failures} directories unavailable':''}',
        style:const TextStyle(color:DesktopStyle.muted)),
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
          onTap:widget.onPlaySource==null||_resolving?null:()=>_openSources(event,automatic:true),
          title:Text(event.title),
          subtitle:Text('${event.start==null?'Time unconfirmed':MaterialLocalizations.of(context).formatFullDate(event.start!)+' · '+TimeOfDay.fromDateTime(event.start!).format(context)}\n${event.statusLabel} · Select event for sources'),
          isThreeLine:true,
          trailing:Row(mainAxisSize:MainAxisSize.min,children:[
            if(widget.onPlaySource!=null)IconButton(tooltip:'Choose stream source',icon:const Icon(Icons.list),
              onPressed:_resolving?null:()=>_openSources(event)),
            IconButton(tooltip:'Official viewing options',icon:const Icon(Icons.open_in_new),onPressed:()=>_watch(event.league.watchUrl)),
          ]),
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

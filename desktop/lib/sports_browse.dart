import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'desktop_style.dart';
import 'sports_catalog.dart';
import 'live_sources.dart';
import 'event_sources.dart';
import 'live_directory_registry.dart';
import 'sports_hub_widgets.dart';

class SportsBrowse extends StatefulWidget {
  const SportsBrowse({super.key,this.catalog,this.onPlaySource,this.prefs,this.registry,this.onSearch});
  final VoidCallback? onSearch;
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
  SportLeague? _league;
  SportsHubFilter _filter=SportsHubFilter.all;
  late Future<List<SportsEvent>> _events;
  final _favorites=<String>{};
  int _failedLeagues=0;
  int _loadGeneration=0;
  static const _favoritesKey='desktop.live.eventFavorites.v1';
  DateTime? _lastRefresh;
  @override void initState(){
    super.initState();
    _favorites.addAll(widget.prefs?.getStringList(_favoritesKey)??const <String>[]);
    _events=_loadEvents();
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
  Future<List<SportsEvent>> _loadEvents({bool refresh=false})async{
    final generation=++_loadGeneration;
    final leagues=_league==null?SportLeague.values:[_league!];
    final results=await Future.wait(leagues.map((league)async{
      try{return await _catalog.load(league,refresh:refresh);}
      catch(_){return null;}
    }));
    final failures=results.where((r)=>r==null).length;
    if(generation==_loadGeneration)_failedLeagues=failures;
    if(failures==leagues.length)throw StateError('Schedule unavailable');
    final events=results.whereType<List<SportsEvent>>().expand((rows)=>rows).toList();
    events.sort((a,b)=>(a.start??DateTime(9999)).compareTo(b.start??DateTime(9999)));
    return events;
  }
  void _select(SportLeague? league){
    if(league==_league)return;
    setState((){_league=league;_failedLeagues=0;_events=_loadEvents();});
  }
  Future<void> _toggleFavorite(SportsEvent event)async{
    final id=event.id;
    setState((){
      if(!_favorites.remove(id))_favorites.add(id);
    });
    try{await widget.prefs?.setStringList(_favoritesKey,_favorites.toList());}catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save favorite.')));
    }
  }
  void _refresh(){
    final now=DateTime.now();
    if(_lastRefresh!=null&&now.difference(_lastRefresh!)<const Duration(seconds:15))return;
    _lastRefresh=now;
    setState(()=>_events=_loadEvents(refresh:true));
    unawaited(_refreshDirectories());
  }
  Future<void> _watch(String url)async{
    try{if(await launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication))return;}catch(_){}
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open the official viewing page.')));
  }
  Widget _section(String title,List<SportsEvent> events){
    if(events.isEmpty)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.only(bottom:28),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          Expanded(child:Text(title,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w600))),
          Text('${events.length} events',style:const TextStyle(color:DesktopStyle.muted,fontSize:12)),
        ]),
        const SizedBox(height:14),
        LayoutBuilder(builder:(context,box){
          final columns=box.maxWidth>=1200?4:box.maxWidth>=860?3:box.maxWidth>=540?2:1;
          const gap=14.0;
          final width=(box.maxWidth-gap*(columns-1))/columns;
          return Wrap(spacing:gap,runSpacing:gap,children:[
            for(final event in events)SizedBox(width:width,height:276,child:SportsEventCard(
              key:ValueKey('sports-event-${event.id}'),event:event,favorite:_favorites.contains(event.id),
              onOpen:_resolving?null:()=>widget.onPlaySource==null?_watch(event.league.watchUrl):_openSources(event,automatic:true),
              onFavorite:()=>unawaited(_toggleFavorite(event)),
              onSources:widget.onPlaySource==null||_resolving?null:()=>_openSources(event),
              onOfficial:()=>_watch(event.league.watchUrl))),
          ]);
        }),
      ],
    ));
  }
  Widget _empty(String title,String message,IconData icon)=>Container(
    width:double.infinity,padding:const EdgeInsets.symmetric(horizontal:24,vertical:34),
    decoration:BoxDecoration(color:DesktopStyle.panel,borderRadius:BorderRadius.circular(14)),
    child:Column(children:[
      Icon(icon,size:34,color:DesktopStyle.muted),const SizedBox(height:12),
      Text(title,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w600)),
      const SizedBox(height:6),Text(message,textAlign:TextAlign.center,style:const TextStyle(color:DesktopStyle.muted)),
    ]),
  );
  Widget _hub(List<SportsEvent> events){
    final featured=featuredSportsEvent(events);
    final filtered=filterSportsEvents(events,_filter,_favorites);
    final live=filtered.where(sportsIsLive).toList();
    final upcoming=filtered.where(sportsIsUpcoming).toList();
    final finished=filtered.where((e)=>e.statusLabel=='Finished').toList();
    final other=filtered.where((e)=>!sportsIsLive(e)&&!sportsIsUpcoming(e)&&e.statusLabel!='Finished').toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      SportsHero(event:featured,favorite:featured!=null&&_favorites.contains(featured.id),
        onOpen:featured==null||_resolving?null:()=>widget.onPlaySource==null?_watch(featured.league.watchUrl):_openSources(featured,automatic:true),
        onOfficial:featured==null?null:()=>_watch(featured.league.watchUrl),
        onFavorite:featured==null?null:()=>unawaited(_toggleFavorite(featured)),
        onSearch:widget.onSearch),
      const SizedBox(height:26),
      Row(children:[
        Expanded(child:Text(_league==null?'Sports events':'${_league!.label} events',
          style:const TextStyle(fontSize:23,fontWeight:FontWeight.w700))),
        IconButton(onPressed:_refresh,tooltip:'Refresh schedule',icon:const Icon(Icons.refresh)),
      ]),
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        for(final filter in SportsHubFilter.values)
          ChoiceChip(label:Text(filter==SportsHubFilter.live?'Live now · ${events.where(sportsIsLive).length}':filter.label),
            selected:_filter==filter,onSelected:(_)=>setState(()=>_filter=filter)),
      ]),
      const SizedBox(height:20),
      if(_failedLeagues>0)Padding(padding:const EdgeInsets.only(bottom:14),
        child:Text('Some league schedules are temporarily unavailable.',style:const TextStyle(color:DesktopStyle.muted))),
      if(filtered.isEmpty)_empty(
        _filter==SportsHubFilter.live?'No reported live events':_filter==SportsHubFilter.favorites?'No saved events in this view':_filter==SportsHubFilter.upcoming?'No upcoming events returned':'No events returned',
        _filter==SportsHubFilter.favorites?'Bookmark an event to find it here.':'Try another competition or refresh the schedule.',
        _filter==SportsHubFilter.favorites?Icons.bookmark_border:Icons.event_busy),
      _section('Live now',live),
      _section('Coming up',upcoming),
      _section('Other events',other),
      _section('Finished',finished),
    ]);
  }
  @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[
      const Expanded(child:Text('Competitions',style:TextStyle(fontSize:15,fontWeight:FontWeight.w600,color:DesktopStyle.muted))),
      if(widget.onPlaySource!=null)IconButton(
        tooltip:'Advanced livestream settings',
        onPressed:_loadingDirectory||_resolving?null:_configurePublisher,icon:const Icon(Icons.settings_outlined)),
      if(widget.onPlaySource!=null&&_registry.endpoints.isNotEmpty)IconButton(
        tooltip:'Open content ID',onPressed:_resolving?null:_joinContent,icon:const Icon(Icons.key)),
    ]),
    const SizedBox(height:8),
    Wrap(spacing:10,runSpacing:8,children:[
      ChoiceChip(avatar:const Icon(Icons.grid_view,size:18),label:const Text('All sports'),
        selected:_league==null,onSelected:(_)=>_select(null)),
      for(final league in SportLeague.values)
        ChoiceChip(avatar:Icon(sportIcon(league),size:18),label:Text('${league.sport} · ${league.label}'),
          selected:_league==league,onSelected:(_)=>_select(league)),
    ]),
    const SizedBox(height:20),
    if(_loadingDirectory||_resolving)const LinearProgressIndicator(),
    FutureBuilder<List<SportsEvent>>(future:_events,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return const Column(children:[
        DesktopSkeleton(height:330),SizedBox(height:20),DesktopSkeleton(height:170),
      ]);
      if(snapshot.hasError)return Column(children:[
        _empty('Schedule unavailable','Refresh to retry the sports schedule.',Icons.cloud_off),
        const SizedBox(height:12),OutlinedButton.icon(onPressed:_refresh,icon:const Icon(Icons.refresh),label:const Text('Retry')),
      ]);
      return _hub(snapshot.data??const <SportsEvent>[]);
    }),
    const SizedBox(height:24),
    const Text('Official viewing options',style:TextStyle(fontSize:19,fontWeight:FontWeight.w600)),
    const SizedBox(height:12),
    Wrap(spacing:8,runSpacing:8,children:[
      for(final league in _league==null?SportLeague.values:[_league!])
        OutlinedButton.icon(onPressed:()=>_watch(league.watchUrl),icon:const Icon(Icons.open_in_new),label:Text(league.watchLabel)),
      OutlinedButton.icon(onPressed:()=>_watch('https://www.youtube.com/channel/UCXDG9ue-emCN8Ad3h7lERqQ/streams'),icon:const Icon(Icons.open_in_new),label:const Text('One Sports PH live channel')),
      OutlinedButton.icon(onPressed:()=>_watch('https://www.redbull.com/ph-en/'),icon:const Icon(Icons.open_in_new),label:const Text('Red Bull TV')),
    ]),
    const SizedBox(height:10),
    const Text('Schedules from TheSportsDB · local times · broadcast availability varies by provider and region.',
      style:TextStyle(color:DesktopStyle.muted,fontSize:12)),
  ]);
}

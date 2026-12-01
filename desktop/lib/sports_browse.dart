import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'desktop_style.dart';
import 'sports_catalog.dart';
import 'live_sources.dart';
import 'live_directory_registry.dart';
import 'sports_hub_widgets.dart';

class SportsBrowse extends StatefulWidget {
  const SportsBrowse({super.key,this.catalog,this.onPlaySource,this.prefs,this.registry,this.onSearch,this.onWatchEvent});
  final VoidCallback? onSearch;
  final Future<void> Function(SportsEvent,Future<LiveFeed?> Function())? onWatchEvent;
  final SharedPreferences? prefs;
  final LiveDirectoryRegistry? registry;
  final SportsCatalog? catalog;
  final ValueChanged<LiveFeed>? onPlaySource;
  @override State<SportsBrowse> createState()=>_SportsBrowseState();
}
class _SportsBrowseState extends State<SportsBrowse>{
  late final SportsCatalog _catalog=widget.catalog??SportsCatalog();
  // Only app-managed directories are used; legacy manual URL preferences
  // are not read by the normal desktop experience.
  late final _registry=widget.registry??LiveDirectoryRegistry();
  late final _resolver=LiveSourceResolver([_registry]);
  bool _loadingDirectory=false,_resolving=false;
  Timer? _directoryTimer,_scheduleTimer;
  bool _scheduleRefreshing=false,_scheduleStale=false;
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
    _scheduleTimer=Timer.periodic(const Duration(minutes:1),(_)=>_refresh());
    if(widget.onPlaySource!=null&&_registry.endpoints.isNotEmpty){
      unawaited(_refreshDirectories());
      _scheduleDirectoryRefresh();
    }
  }
  @override void dispose(){
    _directoryTimer?.cancel();
    _scheduleTimer?.cancel();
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
  Future<LiveFeed?> _resolveEventFeed(SportsEvent event)async{
    if(_registry.endpoints.isEmpty&&widget.registry==null)return null;
    try{
      final listingsTask=_catalog.broadcastListings(event);
      await _registry.refresh();
      final candidates=await _registry.eventSources(event);
      final listings=await listingsTask;
      final ranked=LiveSourceResolver.prioritizeBroadcasters(candidates,listings.map((r)=>r.channelKey).whereType<String>());
      return await _resolver.firstAvailable(ranked,allowMappedAce:widget.onWatchEvent!=null);
    }catch(_){return null;}
  }
  Future<void> _openEvent(SportsEvent event)async{
    if(_resolving)return;
    if(sportsIsLive(event)){
      setState(()=>_resolving=true);
      try{
        if(widget.onWatchEvent!=null){
          await widget.onWatchEvent!(event,()=>_resolveEventFeed(event));
          return;
        }
        final feed=await _resolveEventFeed(event);
        if(!mounted)return;
        if(feed!=null&&widget.onPlaySource!=null){widget.onPlaySource!(feed);return;}
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('No broadcast available right now.')));
      }finally{if(mounted)setState(()=>_resolving=false);}
      return;
    }
    final broadcasterTask=_catalog.broadcasterLabels(event);
    await showDialog<void>(context:context,builder:(dialogContext)=>AlertDialog(
      title:Text(event.title),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Wrap(spacing:10,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
          SportsStatus(event),Text(event.league.label),
        ]),
        const SizedBox(height:12),
        Text(sportsTime(dialogContext,event),style:const TextStyle(color:DesktopStyle.muted)),
        const SizedBox(height:12),
        FutureBuilder<List<String>>(future:broadcasterTask,builder:(context,snapshot){
          final names=snapshot.data??event.broadcasterLabels;
          return Text(names.isEmpty?(snapshot.connectionState==ConnectionState.done?'Scheduled broadcasters not available.':'Checking broadcaster schedule…'):'Scheduled broadcasters: ${names.join(' · ')}',
            maxLines:5,overflow:TextOverflow.ellipsis,style:const TextStyle(color:DesktopStyle.muted));
        }),
        const SizedBox(height:16),
        Text(event.statusLabel=='Finished'?'This event has ended.':
          sportsIsUpcoming(event)?'This event has not started yet.':
          event.statusLabel=='Postponed / cancelled'?'This event is postponed or cancelled.':'Live status is not confirmed.'),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Close'))],
    ));
  }
  Future<List<SportsEvent>> _loadEvents({bool refresh=false})async{
    final generation=++_loadGeneration;
    final leagues=_league==null?_catalog.competitions:[_league!];
    final results=<List<SportsEvent>?>[];
    // Bound competition-level concurrency as the catalog grows.
    for(var i=0;i<leagues.length;i+=4){
      results.addAll(await Future.wait(leagues.skip(i).take(4).map((league)async{
        try{return await _catalog.load(league,refresh:refresh);}
        catch(_){return null;}
      })));
      if(!mounted||generation!=_loadGeneration)return [];
    }
    final failures=results.where((r)=>r==null).length;
    if(generation==_loadGeneration)_failedLeagues=failures;
    if(failures==leagues.length)throw StateError('Schedule unavailable');
    final events=results.whereType<List<SportsEvent>>().expand((rows)=>rows).toList();
    events.sort((a,b)=>(a.start??DateTime(9999)).compareTo(b.start??DateTime(9999)));
    return events;
  }
  void _select(SportLeague? league){
    if(league==_league)return;
    setState((){_league=league;_failedLeagues=0;_scheduleStale=false;_events=_loadEvents();});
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
  void _refresh()async{
    final now=DateTime.now();
    if(!mounted||_scheduleRefreshing||_resolving||
      (_lastRefresh!=null&&now.difference(_lastRefresh!)<const Duration(seconds:15)))return;
    _lastRefresh=now;
    setState(()=>_scheduleRefreshing=true);
    unawaited(_refreshDirectories());
    final request=_loadEvents(refresh:true);
    final generation=_loadGeneration;
    try{
      final events=await request;
      if(mounted&&generation==_loadGeneration)setState((){
        _scheduleStale=false;_events=Future.value(events);
      });
    }catch(_){
      if(mounted&&generation==_loadGeneration)setState(()=>_scheduleStale=true);
    }finally{if(mounted)setState(()=>_scheduleRefreshing=false);}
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
              onOpen:_resolving?null:()=>_openEvent(event),
              onFavorite:()=>unawaited(_toggleFavorite(event)),
              onSources:null)),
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
        onOpen:featured==null||_resolving?null:()=>_openEvent(featured),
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
      if(_scheduleStale)const Padding(padding:EdgeInsets.only(bottom:14),child:Text('Refresh unavailable. Showing last loaded schedule.',style:TextStyle(color:DesktopStyle.muted))),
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
    ]),
    const SizedBox(height:8),
    Wrap(spacing:10,runSpacing:8,children:[
      ChoiceChip(avatar:const Icon(Icons.grid_view,size:18),label:const Text('All sports'),
        selected:_league==null,onSelected:(_)=>_select(null)),
      for(final league in _catalog.competitions)
        ChoiceChip(avatar:Icon(sportIcon(league),size:18),label:Text('${league.sport} · ${league.label}'),
          selected:_league==league,onSelected:(_)=>_select(league)),
    ]),
    const SizedBox(height:20),
    if(_loadingDirectory||_resolving||_scheduleRefreshing)const LinearProgressIndicator(minHeight:2),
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
    const SizedBox(height:16),
    Text('Schedules from TheSportsDB · WPA calendar${_catalog.experimentalNbaScoreboard?' · ESPN scoreboards (experimental)':''} · local times · broadcast availability varies by provider and region.',
      style:TextStyle(color:DesktopStyle.muted,fontSize:12)),
  ]);
}

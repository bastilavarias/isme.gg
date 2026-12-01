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
  String? _sport;
  SportsHubFilter _filter=SportsHubFilter.all;
  int _visibleLimit=12;
  static const _featured=<String,List<SportLeague>>{
    'Basketball':[SportLeague.nba,SportLeague.ncaaMen,SportLeague.ncaaWomen,SportLeague.wnba],
    'Football':[SportLeague.football,SportLeague.championsLeague,SportLeague.laLiga],
    'Combat sports':[SportLeague.ufc,SportLeague.one,SportLeague.pfl,SportLeague.boxing],
    'Billiards':[SportLeague.pool],
    'Motorsport':[SportLeague.f1,SportLeague.motoGp],
    'American football':[SportLeague.nfl,SportLeague.collegeFootball],
  };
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
    final available=_catalog.competitions.toSet();
    final leagues=(_sport==null?_featured.values.expand((items)=>items):_featured[_sport]!)
      .where(available.contains).toList(growable:false);
    final results=<List<SportsEvent>?>[];
    // Bound competition-level concurrency as the catalog grows.
    for(var i=0;i<leagues.length;i+=4){
      results.addAll(await Future.wait(leagues.skip(i).take(4).map((league)async{
        try{return await _catalog.load(league,refresh:refresh);}
        catch(_){return null;}
      })));
      if(!mounted||generation!=_loadGeneration)return [];
    }
    if(leagues.isEmpty)return [];
    final failures=results.where((r)=>r==null).length;
    if(generation==_loadGeneration)_failedLeagues=failures;
    if(failures==leagues.length)throw StateError('Schedule unavailable');
    final events=results.whereType<List<SportsEvent>>().expand((rows)=>rows).toList();
    events.sort((a,b)=>(a.start??DateTime(9999)).compareTo(b.start??DateTime(9999)));
    return events;
  }
  void _select(String? sport){
    if(sport==_sport)return;
    setState((){_sport=sport;_visibleLimit=12;_failedLeagues=0;_scheduleStale=false;_events=_loadEvents();});
  }
  void _setFilter(SportsHubFilter filter){
    setState((){_filter=filter;_visibleLimit=12;});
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
  Widget _section(String title,List<SportsEvent> events,{int? limit,VoidCallback? more}){
    if(events.isEmpty)return const SizedBox.shrink();
    final visible=limit==null?events:events.take(limit).toList(growable:false);
    return Padding(padding:const EdgeInsets.only(bottom:28),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          Expanded(child:Text(title,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w600))),
          if(more!=null&&visible.length<events.length)
            TextButton(onPressed:more,child:const Text('See more'))
          else Text('${events.length} events',style:const TextStyle(color:DesktopStyle.muted,fontSize:12)),
        ]),
        const SizedBox(height:14),
        LayoutBuilder(builder:(context,box){
          final columns=box.maxWidth>=1200?4:box.maxWidth>=860?3:box.maxWidth>=540?2:1;
          const gap=14.0;
          final width=(box.maxWidth-gap*(columns-1))/columns;
          return Wrap(spacing:gap,runSpacing:gap,children:[
            for(final event in visible)SizedBox(width:width,height:276,child:SportsEventCard(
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
  Widget _sportNavigation()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('Featured sports',style:TextStyle(fontSize:19,fontWeight:FontWeight.w600)),
    const SizedBox(height:12),
    LayoutBuilder(builder:(context,box){
      final categories=_featured.entries.where((entry)=>entry.value.any(_catalog.competitions.contains)).toList();
      const gap=10.0;
      final columns=box.maxWidth>=850?categories.length+1:box.maxWidth>=500?4:2;
      final width=(box.maxWidth-gap*(columns-1))/columns;
      Widget tile(String title,IconData icon,String? value){
        final selected=_sport==value;
        return SizedBox(width:width,height:82,child:Material(
          color:selected?DesktopStyle.accent.withValues(alpha:.12):DesktopStyle.panel,
          borderRadius:BorderRadius.circular(12),clipBehavior:Clip.antiAlias,
          child:InkWell(onTap:()=>_select(value),child:Padding(
            padding:const EdgeInsets.symmetric(horizontal:8,vertical:10),
            child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
              Icon(icon,size:25,color:selected?DesktopStyle.accent:Colors.white70),
              const SizedBox(height:7),
              Text(title,maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
                style:TextStyle(fontSize:12,fontWeight:FontWeight.w600,color:selected?DesktopStyle.accent:Colors.white)),
            ]),
          )),
        ));
      }
      return Wrap(spacing:gap,runSpacing:gap,children:[
        tile('Featured',Icons.star_outline,null),
        for(final entry in categories)tile(entry.key,sportIcon(entry.value.first),entry.key),
      ]);
    }),
  ]);

  Widget _filterNavigation(List<SportsEvent> events)=>Row(children:[
    Expanded(child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
      for(final filter in SportsHubFilter.values)
        Padding(padding:const EdgeInsets.only(right:18),child:InkWell(
          onTap:()=>_setFilter(filter),
          child:Container(padding:const EdgeInsets.symmetric(vertical:12,horizontal:3),
            decoration:BoxDecoration(border:Border(bottom:BorderSide(
              width:2,color:_filter==filter?DesktopStyle.accent:Colors.transparent))),
            child:Text(switch(filter){
              SportsHubFilter.all=>'Overview',
              SportsHubFilter.live=>'Live now · ${events.where(sportsIsLive).length}',
              SportsHubFilter.upcoming=>'Schedule',
              SportsHubFilter.favorites=>'Favorites',
            },style:TextStyle(fontWeight:FontWeight.w600,
              color:_filter==filter?DesktopStyle.accent:DesktopStyle.muted)),
          ),
        )),
    ]))),
    IconButton(onPressed:_refresh,tooltip:'Refresh schedule',icon:const Icon(Icons.refresh)),
  ]);

  Widget _noLive()=>Container(
    width:double.infinity,
    padding:const EdgeInsets.all(22),
    decoration:BoxDecoration(color:DesktopStyle.panel,borderRadius:BorderRadius.circular(14)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Row(children:[Icon(Icons.live_tv_outlined,size:22,color:DesktopStyle.muted),
        SizedBox(width:10),Expanded(child:Text('No live events reported',style:TextStyle(fontSize:19,fontWeight:FontWeight.w600)))]),
      const SizedBox(height:8),
      Text(_failedLeagues>0?'Some schedules could not be loaded. Check again or browse the upcoming schedule.':'No events are currently reported live in this selection. Check back for the next event.',
        style:const TextStyle(color:DesktopStyle.muted)),
      const SizedBox(height:12),
      Wrap(spacing:10,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:_refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh')),
        TextButton(onPressed:()=>_setFilter(SportsHubFilter.upcoming),child:const Text('Upcoming schedule')),
        if(widget.onSearch!=null)TextButton(onPressed:widget.onSearch,child:const Text('Browse live channels')),
      ]),
    ]),
  );

  Widget _hub(List<SportsEvent> events){
    final filtered=filterSportsEvents(events,_filter,_favorites);
    final live=filtered.where(sportsIsLive).toList();
    final upcoming=filtered.where(sportsIsUpcoming).toList();
    final finished=events.where((e)=>e.statusLabel=='Finished').toList();
    final isOverview=_filter==SportsHubFilter.all;
    final isLive=_filter==SportsHubFilter.live;
    final featured=live.isEmpty?null:live.first;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _filterNavigation(events),
      const SizedBox(height:20),
      if(_scheduleStale)const Padding(padding:EdgeInsets.only(bottom:14),child:Text('Refresh unavailable. Showing last loaded schedule.',style:TextStyle(color:DesktopStyle.muted))),
      if(_failedLeagues>0)const Padding(padding:EdgeInsets.only(bottom:14),
        child:Text('Some league schedules are temporarily unavailable.',style:TextStyle(color:DesktopStyle.muted))),
      if((isOverview||isLive)&&featured!=null)...[
        SportsHero(event:featured,favorite:_favorites.contains(featured.id),
          onOpen:_resolving?null:()=>_openEvent(featured),
          onFavorite:()=>unawaited(_toggleFavorite(featured)),onSearch:null),
        const SizedBox(height:24),
      ]else if(isOverview||isLive)...[
        _noLive(),
        const SizedBox(height:24),
      ],
      if(isOverview||isLive)
        _section('Live now',live,limit:_visibleLimit,more:()=>setState(()=>_visibleLimit+=12)),
      if(isOverview)
        _section('Coming up',featuredUpcoming(upcoming,limit:8),limit:8,more:null),
      if(isOverview&&upcoming.length>8)
        Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:()=>_setFilter(SportsHubFilter.upcoming),child:const Text('View upcoming schedule'))),
      if(_filter==SportsHubFilter.upcoming)...[
        if(upcoming.isEmpty)_empty('No upcoming events returned','Refresh the schedule to check for new events.',Icons.event_busy),
        _section('Upcoming events',upcoming,limit:_visibleLimit,more:()=>setState(()=>_visibleLimit+=12)),
      ],
      if(_filter==SportsHubFilter.favorites)...[
        if(filtered.isEmpty)_empty('No saved events in this view','Bookmark an event to find it here.',Icons.bookmark_border),
        _section('Saved events',filtered,limit:_visibleLimit,more:()=>setState(()=>_visibleLimit+=12)),
      ],
      if(isOverview&&finished.isNotEmpty)
        _section('Recent results',finished.reversed.take(4).toList(),limit:4),
    ]);
  }
  @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _sportNavigation(),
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

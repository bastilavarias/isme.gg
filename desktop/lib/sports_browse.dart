import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'desktop_style.dart';
import 'sports_catalog.dart';
import 'live_sources.dart';
import 'live_directory_registry.dart';
import 'sports_hub_widgets.dart';
import 'sports_artwork.dart';
import 'ace_live.dart';
import 'ace_search_dialog.dart';

class SportsBrowse extends StatefulWidget {
  const SportsBrowse({super.key,this.catalog,this.onPlaySource,this.prefs,this.registry,this.onAcePlay,this.onWatchEvent});
  final ValueChanged<AceLiveResult>? onAcePlay;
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
  bool _discover=false,_channels=false;
  String _sport='',_competition='',_date='any';
  SportsHubFilter _filter=SportsHubFilter.all;
  final _query=TextEditingController();
  int _visibleLimit=12;
  static const _featured=<String,List<SportLeague>>{
    'NBA':[SportLeague.nba],
    'UFC':[SportLeague.ufc],
    'Football':[SportLeague.football,SportLeague.championsLeague,SportLeague.laLiga],
    'Billiards':[SportLeague.pool],
    'Formula 1':[SportLeague.f1],
  };
  late Future<List<SportsEvent>> _events;
  int _failedLeagues=0,_loadGeneration=0;
  DateTime? _lastRefresh;
  @override void initState(){
    super.initState();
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
    _query.dispose();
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
  List<SportLeague> get _eligible {
    final all=_catalog.competitions;
    if(!_discover)return _featured.values.expand((rows)=>rows).where(all.contains).toList();
    return all.where((league)=>(_sport.isEmpty||league.sport==_sport)&&
      (_competition.isEmpty||league.id==_competition)).toList();
  }
  bool get _hasFilters=>_query.text.trim().isNotEmpty||_sport.isNotEmpty||
    _competition.isNotEmpty||_date!='any'||_filter!=SportsHubFilter.all;
  Future<List<SportsEvent>> _loadEvents({bool refresh=false})async{
    final generation=++_loadGeneration;
    if(_discover&&(_channels||!_hasFilters))return [];
    final leagues=_eligible;
    final results=<List<SportsEvent>?>[];
    for(var i=0;i<leagues.length;i+=4){
      results.addAll(await Future.wait(leagues.skip(i).take(4).map((league)async{
        try{return await _catalog.load(league,refresh:refresh);}catch(_){return null;}
      })));
      if(!mounted||generation!=_loadGeneration)return [];
    }
    if(leagues.isEmpty)return [];
    final failures=results.where((r)=>r==null).length;
    if(generation==_loadGeneration)_failedLeagues=failures;
    if(failures==leagues.length)throw StateError('Schedule unavailable');
    final events=results.whereType<List<SportsEvent>>().expand((rows)=>rows).toList();
    return events..sort((a,b)=>(a.start??DateTime(9999)).compareTo(b.start??DateTime(9999)));
  }
  void _reload(){
    _failedLeagues=0;_scheduleStale=false;_visibleLimit=12;
    _searchLoaded=_discover&&_hasFilters;
    _events=_loadEvents();
  }
  void _scrollTop(){
    final position=Scrollable.maybeOf(context)?.position;
    if(position!=null&&position.hasContentDimensions)position.jumpTo(position.minScrollExtent);
  }
  void _goHome(){
    _scrollTop();
    setState((){
      _discover=false;_channels=false;_sport='';_competition='';_date='any';
      _query.clear();_filter=SportsHubFilter.all;_reload();
    });
  }
  void _goDiscover({String sport='',String competition='',SportsHubFilter filter=SportsHubFilter.all,bool channels=false}){
    _scrollTop();
    setState((){
      _discover=true;_channels=channels;_sport=sport;_competition=competition;_date='any';
      _query.clear();_filter=filter;_reload();
    });
  }
  void _refresh()async{
    final now=DateTime.now();
    if(!mounted||_scheduleRefreshing||_resolving||(_discover&&(_channels||!_hasFilters))||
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
  Widget _section(String title,List<SportsEvent> events,{int limit=12,VoidCallback? more}){
    if(events.isEmpty)return const SizedBox.shrink();
    final visible=events.take(limit).toList();
    return Padding(padding:const EdgeInsets.only(bottom:24),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Expanded(child:Text(title,style:const TextStyle(fontSize:22,fontWeight:FontWeight.w600))),
        if(more!=null&&events.length>visible.length)TextButton(onPressed:more,child:const Text('View all')),
      ]),
      const SizedBox(height:12),
      LayoutBuilder(builder:(context,box){
        final columns=box.maxWidth>=1200?4:box.maxWidth>=760?3:box.maxWidth>=480?2:1;
        const gap=14.0;
        final width=(box.maxWidth-gap*(columns-1))/columns;
        return Wrap(spacing:gap,runSpacing:gap,children:[
          for(final event in visible)SizedBox(width:width,height:228,child:SportsEventCard(
            key:ValueKey('sports-event-${event.id}'),event:event,onOpen:_resolving?null:()=>_openEvent(event))),
        ]);
      }),
    ]));
  }

  Widget _empty(String title,String message)=>Container(
    width:double.infinity,padding:const EdgeInsets.all(22),
    decoration:BoxDecoration(color:DesktopStyle.panel,borderRadius:BorderRadius.circular(12)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
      const SizedBox(height:8),Text(message,style:const TextStyle(color:DesktopStyle.muted)),
    ]),
  );

  Widget _navButton(String title,IconData icon,bool selected,VoidCallback action)=>TextButton.icon(
    onPressed:action,icon:Icon(icon,size:19),label:Text(title),
    style:TextButton.styleFrom(
      minimumSize:const Size(0,44),padding:const EdgeInsets.symmetric(horizontal:16,vertical:10),
      backgroundColor:selected?DesktopStyle.accent.withValues(alpha:.12):Colors.transparent,
      foregroundColor:selected?DesktopStyle.accent:DesktopStyle.muted,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(DesktopStyle.radius)),
      textStyle:const TextStyle(fontSize:14,fontWeight:FontWeight.w600)));

  Widget _navigation()=>Row(children:[
    Expanded(child:Wrap(spacing:8,runSpacing:8,children:[
      _navButton('Home',Icons.home_outlined,!_discover,_goHome),
      _navButton('Search & Discover',Icons.search,_discover,()=>_goDiscover()),
    ])),
    IconButton(onPressed:_scheduleRefreshing||(_discover&&(_channels||!_hasFilters))?null:_refresh,
      tooltip:'Refresh schedule',icon:const Icon(Icons.refresh)),
  ]);

  Widget _posters(List<({String title,String sport,VoidCallback action})> entries,{required bool portrait})=>
    LayoutBuilder(builder:(context,box){
      final columns=portrait?(box.maxWidth>=850?5:box.maxWidth>=520?3:2):
        (box.maxWidth>=1000?4:box.maxWidth>=650?3:2);
      const gap=DesktopStyle.posterGap;
      final width=((box.maxWidth-gap*(columns-1))/columns).clamp(0.0,portrait?220.0:340.0).toDouble();
      return Wrap(spacing:gap,runSpacing:gap,children:[
        for(final entry in entries)SizedBox(width:width,child:SportPoster(
          title:entry.title,sport:entry.sport,onTap:entry.action,portrait:portrait)),
      ]);
    });

  Widget _featuredPosters()=>_posters([
    for(final entry in _featured.entries)(
      title:entry.key,sport:entry.value.first.sport,
      action:()=>_goDiscover(sport:entry.value.first.sport,
        competition:entry.value.length==1?entry.value.first.id:'')),
  ],portrait:true);

  Widget _home(List<SportsEvent> events){
    final live=events.where(sportsIsLive).toList();
    final upcoming=events.where(sportsIsUpcoming).toList();
    final hero=live.isEmpty?null:live.first;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(hero!=null)...[
        SportsHero(event:hero,onOpen:_resolving?null:()=>_openEvent(hero),onSearch:null),
        const SizedBox(height:24),
        _section('Live now',live,limit:8,more:()=>_goDiscover(filter:SportsHubFilter.live)),
      ]else...[
        const Text('Live now',style:TextStyle(fontSize:22,fontWeight:FontWeight.w600)),
        const SizedBox(height:12),
        Container(
          key:const ValueKey('sports-no-live'),
          width:double.infinity,padding:const EdgeInsets.all(20),
          decoration:BoxDecoration(color:DesktopStyle.panel,
            borderRadius:BorderRadius.circular(DesktopStyle.radius)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[
              const Icon(Icons.live_tv_outlined,color:DesktopStyle.muted,size:24),
              const SizedBox(width:12),
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                const Text('No live events reported',
                  style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
                const SizedBox(height:4),
                Text(_failedLeagues>0||_scheduleStale?
                  'Some schedules are unavailable. Try refreshing or browse other events.':
                  'Explore the upcoming schedule while waiting for the next event.',
                  style:const TextStyle(color:DesktopStyle.muted,fontSize:13)),
              ])),
            ]),
            const SizedBox(height:12),
            Wrap(spacing:10,runSpacing:8,children:[
              OutlinedButton.icon(onPressed:()=>_goDiscover(filter:SportsHubFilter.upcoming),
                icon:const Icon(Icons.event_outlined,size:18),label:const Text('Upcoming schedule')),
              if(widget.onAcePlay!=null)TextButton.icon(onPressed:()=>_goDiscover(channels:true),
                icon:const Icon(Icons.live_tv,size:18),label:const Text('Browse live channels')),
            ]),
          ]),
        ),
        const SizedBox(height:26),
      ],
      const Text('Featured sports',style:TextStyle(fontSize:22,fontWeight:FontWeight.w600)),
      const SizedBox(height:12),_featuredPosters(),const SizedBox(height:28),
      _section('Coming up',featuredUpcoming(upcoming,limit:8),limit:8),
      if(upcoming.isNotEmpty)TextButton(onPressed:()=>_goDiscover(filter:SportsHubFilter.upcoming),
        child:const Text('View upcoming schedule')),
    ]);
  }

  Widget _dropdown(String title,String value,List<DropdownMenuItem<String>> items,ValueChanged<String> changed)=>
    Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14)),
      const SizedBox(height:5),
      DropdownButtonFormField<String>(
        key:ValueKey('$title:$value'),initialValue:value,isExpanded:true,items:items,
        style:const TextStyle(fontSize:14,color:DesktopStyle.ink),
        onChanged:(value){if(value!=null)changed(value);}),
    ]);

  DropdownMenuItem<String> _option(String value,String title)=>DropdownMenuItem(value:value,
    child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis));

  Widget _discoverControls(){
    final sports=_catalog.competitions.map((l)=>l.sport).toSet().toList()..sort();
    final leagues=_catalog.competitions.where((l)=>_sport.isEmpty||l.sport==_sport).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Search & Discover',style:TextStyle(fontSize:30,fontWeight:FontWeight.w700)),
      const SizedBox(height:16),
      Wrap(spacing:8,runSpacing:8,children:[
        _navButton('Events',Icons.event_outlined,!_channels,()=>_goDiscover()),
        if(widget.onAcePlay!=null)_navButton('Live channels',Icons.live_tv,_channels,()=>_goDiscover(channels:true)),
      ]),
      if(!_channels)...[
        const SizedBox(height:8),
        TextField(key:const ValueKey('sports-event-search'),controller:_query,maxLength:120,
          decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'Search teams, athletes, events or competitions',
            counterText:'',suffixIcon:IconButton(tooltip:'Clear search',onPressed:()=>setState((){
              _query.clear();if(!_hasFilters)_reload();_visibleLimit=12;
            }),icon:const Icon(Icons.close))),
          onChanged:(_)=>setState((){
            _visibleLimit=12;
            // Start the schedule query once, then filter loaded events locally.
            if(!_hasFilters||!_searchLoaded){_reload();_searchLoaded=_hasFilters;}
          })),
        const SizedBox(height:16),
        LayoutBuilder(builder:(context,box){
          final columns=box.maxWidth>=900?4:box.maxWidth>=440?2:1;
          const gap=12.0;
          final width=(box.maxWidth-gap*(columns-1))/columns;
          final fields=[
          _dropdown('Sport',_sport,[_option('','All sports'),for(final sport in sports)_option(sport,sport)],
            (value)=>setState((){_sport=value;_competition='';_searchLoaded=_hasFilters;_reload();})),
          _dropdown('Competition',_competition,[_option('','All competitions'),for(final league in leagues)_option(league.id,league.label)],
            (value)=>setState((){_competition=value;_searchLoaded=_hasFilters;_reload();})),
          _dropdown('Date',_date,[_option('any','Any date'),_option('today','Today'),_option('week','Next 7 days')],
            (value)=>setState((){_date=value;_searchLoaded=_hasFilters;_reload();})),
          _dropdown('Status',_filter.name,[for(final f in SportsHubFilter.values)_option(f.name,f.label)],
            (value)=>setState((){_filter=SportsHubFilter.values.byName(value);_searchLoaded=_hasFilters;_reload();})),
          ];
          return Wrap(spacing:gap,runSpacing:16,children:[
            for(final field in fields)SizedBox(width:width,child:field),
          ]);
        }),
        Align(alignment:Alignment.centerRight,child:TextButton(
          onPressed:_hasFilters?()=>_goDiscover():null,child:const Text('Reset filters'))),
        const SizedBox(height:12),
      ],
    ]);
  }
  bool _searchLoaded=false;

  Widget _discoverEvents(List<SportsEvent> events){
    if(!_hasFilters){
      final sports=_catalog.competitions.map((l)=>l.sport).toSet().toList()..sort();
      return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Browse by sport',style:TextStyle(fontSize:22,fontWeight:FontWeight.w600)),
        const SizedBox(height:12),
        _posters([for(final sport in sports)(title:sport,sport:sport,action:()=>_goDiscover(sport:sport))],portrait:false),
      ]);
    }
    final now=DateTime.now();
    final today=DateTime(now.year,now.month,now.day);
    final words=_query.text.toLowerCase().trim().split(RegExp(r'\s+')).where((w)=>w.isNotEmpty);
    final filtered=filterSportsEvents(events,_filter).where((event){
      final haystack=[event.title,event.league.label,event.league.sport,event.homeTeam??'',event.awayTeam??''].join(' ').toLowerCase();
      if(!words.every(haystack.contains))return false;
      if(_date=='any')return true;
      final date=event.calendarDate??event.start?.toLocal();
      if(date==null)return false;
      final day=DateTime(date.year,date.month,date.day);
      return !day.isBefore(today)&&day.isBefore(today.add(Duration(days:_date=='today'?1:7)));
    }).toList();
    final live=filtered.where(sportsIsLive).toList();
    final other=filtered.where((e)=>!sportsIsLive(e)).toList();
    if(filtered.isEmpty)return _empty('No matching events','Try a different keyword or filter. Schedule coverage varies by provider.');
    final ordered=[...live,...other];
    return _section('Events · ${ordered.length}',ordered,limit:_visibleLimit,
      more:()=>setState(()=>_visibleLimit+=12));
  }

  @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _navigation(),
    const SizedBox(height:20),
    if(_discover)_discoverControls(),
    if(_loadingDirectory||_resolving||_scheduleRefreshing)const LinearProgressIndicator(minHeight:2),
    if(_discover&&_channels&&widget.onAcePlay!=null)
      AceSearchPanel(prefs:widget.prefs,onSelected:widget.onAcePlay!)
    else FutureBuilder<List<SportsEvent>>(future:_events,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return const Column(children:[
        DesktopSkeleton(height:280),SizedBox(height:20),DesktopSkeleton(height:150),
      ]);
      final data=snapshot.data??const <SportsEvent>[];
      return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        if(_scheduleStale||_failedLeagues>0||snapshot.hasError)
          const Padding(padding:EdgeInsets.only(bottom:12),child:Text('Some schedules could not be refreshed.',style:TextStyle(color:DesktopStyle.muted))),
        if(snapshot.hasError)TextButton(onPressed:_refresh,child:const Text('Retry schedule')),
        if(_discover)_discoverEvents(data)else _home(data),
      ]);
    }),
    const SizedBox(height:16),
  ]);
}

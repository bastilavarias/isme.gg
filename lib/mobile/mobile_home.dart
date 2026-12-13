import 'dart:async';
import 'package:flutter/material.dart';
import '../design.dart';
import '../wordmark.dart';
import '../presence.dart';
import '../my_list.dart';
import '../addons/addon_screen.dart';
import '../addons/addon_store.dart';
import '../engine.dart';
import '../platform_rail.dart';
import '../player.dart';
import '../support_menu.dart';
import '../system_notice.dart';
import '../home_sections.dart';
import '../catalog_skeleton.dart';
import '../home_metadata_adapter.dart';
import '../catalog_region.dart';
import '../metadata_home.dart';
import '../category_catalog.dart';
import '../back_navigation.dart';
import '../next_episode.dart';
import '../offline_transport.dart';
import '../offline_ui.dart';
import 'mobile_details.dart';
import 'mobile_discovery.dart';
import 'mobile_library.dart';
import 'mobile_widgets.dart';

class MobileHome extends StatefulWidget{
  final NativeEngine engine;
  final History history;
  const MobileHome({super.key,required this.engine,required this.history});
  @override State<MobileHome> createState()=>_MobileHomeState();
}
class _MobileHomeState extends State<MobileHome> with WidgetsBindingObserver{
  AndroidOfflineLibrary? downloads,_initialDownloads;
  List<String> get navigation=>['Home','Search',if(downloads!=null)'Downloads','Add-ons'];
  Future<void> loadDownloads()async{
    if(engine.tv)return;
    final manager=AndroidOfflineLibrary(engine:engine);
    _initialDownloads=manager;
    try{
      await manager.refresh();
      if(!mounted)return;
      manager.setVisible(WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed);
      setState(()=>downloads=manager);
    }catch(_){manager.dispose();/* Keep browsing available if the offline store cannot open. */}
    finally{if(identical(_initialDownloads,manager))_initialDownloads=null;}
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    downloads?.setVisible(state==AppLifecycleState.resumed);
  }
  final verifiedWeekly=<String>{};
  late final homeMetadata=HomeMetadataAdapter(widget.history.prefs);
  String? appliedRegion;
  bool regionLoading=false;
  final serverKeys=<String>{};
  void changeRegion(){if(mounted)unawaited(load());}
  bool get mainHome=>category=='Home'&&!filtered;
  final shelves=<String,List<Movie>>{};
  final failures=<String>{};
  final homeScroll=ScrollController(keepScrollOffset:false),searchScroll=ScrollController();
  final query=TextEditingController();
  final searchFocus=FocusNode();
  final pageStorage=PageStorageBucket();
  final menuAnchor=GlobalKey();
  late final MobileLibrary library;
  List<WatchProvider> directory=[],artwork=[];
  PlatformBrand platform=PlatformBrand.all;
  String category='Home',searchCategory='All';
  List<Movie> results=[];
  List<String> recent=[];
  final discoveryArtwork=<String,String>{};
  bool loadingDiscoveryArtwork=false;
  int tab=0,revision=0,searchRevision=0,directoryRevision=0;
  bool busy=true,searching=false,platformBusy=false,searchFailed=false,opening=false;
  Timer? debounce;
  NativeEngine get engine=>widget.engine;
  bool get filtered=>category=='Home'&&platform.key!='all';

  Map<String,String> get rows{
    if(filtered){
      final p=platform.matches(directory),central=engine.platformMetadata?.configured==true,movie=central||p.any((x)=>x.movie),tv=central||p.any((x)=>x.tv);
      return {
        if(tv&&platform.key=='crunchyroll')'tv:anime':'Popular anime',
        if(movie)'movie:popular':'Popular movies',
        if(tv&&platform.key!='crunchyroll')'tv:popular':'Popular series',
        if(movie)'movie:recent':'Recently released movies',
        if(tv)'tv:recent':'Recently released series',
        if(movie)'movie:rated':'Top rated movies',
        if(tv)'tv:rated':'Top rated series',
      };
    }
    final region=appliedRegion??CatalogRegion.current(widget.history.prefs);
    return {
      ...categorySections(category,verifiedWeekly,region:region),
      if(mainHome&&region!='GLOBAL')'region_movies':'Movies from ${CatalogRegion.labels[region]}',
      if(mainHome&&region!='GLOBAL')'region_tv':'TV from ${CatalogRegion.labels[region]}',
    };
  }
  @override void initState(){
    super.initState();library=MobileLibrary(widget.history);
    WidgetsBinding.instance.addObserver(this);unawaited(loadDownloads());
    unawaited(AddonStore.instance.check().catchError((Object _){}));
    recent=(widget.history.prefs.getStringList('isme-mobile-searches')??[]).map((s)=>s.trim()).where((s)=>s.isNotEmpty).toList();
    unawaited(load());unawaited(loadDirectory());
  }
  @override void dispose(){
    WidgetsBinding.instance.removeObserver(this);_initialDownloads?.dispose();downloads?.dispose();
    revision++;searchRevision++;directoryRevision++;debounce?.cancel();
    for(final s in [homeScroll,searchScroll]){s.dispose();}
    homeMetadata.close();query.dispose();searchFocus.dispose();super.dispose();
  }
  Future<void> loadDirectory({bool refresh=false}) async{
    final n=++directoryRevision;
    setState(()=>platformBusy=true);
    try{
      final cached=await engine.watchPlatforms(mode:'cached');
      if(!mounted||n!=directoryRevision)return;
      if(cached.isNotEmpty)setState(()=>directory=cached);
      final data=await engine.watchPlatforms(mode:refresh?'refresh':'normal');
      if(!mounted||n!=directoryRevision)return;
      setState(()=>directory=data);
    }catch(_){}
    finally{if(mounted&&n==directoryRevision)setState(()=>platformBusy=false);}
    if(!mounted||n!=directoryRevision)return;
    if(filtered)unawaited(load(refresh:refresh));
    try{
      final cached=await engine.watchPlatforms(mode:'cached',artworkOnly:true);
      if(!mounted||n!=directoryRevision)return;
      if(cached.isNotEmpty)setState(()=>artwork=cached);
      final data=await engine.watchPlatforms(artworkOnly:true);
      if(mounted&&n==directoryRevision)setState(()=>artwork=data);
    }catch(_){}
  }
  Future<void> load({bool refresh=false}) async{
    final n=++revision;
    final region=CatalogRegion.current(widget.history.prefs);
    final useHome=mainHome;
    if(!useHome){
      for(final key in serverKeys){shelves.remove(key);verifiedWeekly.remove(key);}
      serverKeys.clear();appliedRegion=null;regionLoading=false;
    }
    final brand=filtered?platform:PlatformBrand.all,providers=List<WatchProvider>.of(directory),country=engine.providerCountry;
    bool current()=>mounted&&revision==n&&(brand.key=='all'||country==engine.providerCountry);
    void apply(String key,CatalogSnapshot data){
      if(!current()||useHome&&serverKeys.contains(key))return;
      setState((){if(!filtered)rememberWeekly(verifiedWeekly,key,data);shelves[key]=filtered?data.movies:sectionMovies(key,data);});
    }
    setState((){busy=true;failures.clear();});
    void applyServer(MetadataHome? data){
      if(!current()||!useHome||data==null||data.region!=region)return;
      final snapshots=HomeMetadataAdapter.snapshots(data);
      if(snapshots.isEmpty)return;
      setState((){
        if(appliedRegion!=region){
          for(final key in ['region_movies','region_tv']){serverKeys.remove(key);shelves.remove(key);}
        }
        appliedRegion=region;
        final allowed=rows;
        shelves.removeWhere((key,_)=>!allowed.containsKey(key));
        serverKeys.removeWhere((key)=>!allowed.containsKey(key));
        for(final entry in snapshots.entries){
          if(!allowed.containsKey(entry.key))continue;
          serverKeys.add(entry.key);
          rememberWeekly(verifiedWeekly,entry.key,entry.value);
          shelves[entry.key]=sectionMovies(entry.key,entry.value);
          failures.remove(entry.key);
        }
      });
    }
    if(useHome&&homeMetadata.configured){
      final cached=homeMetadata.cached(region);
      if(cached!=null){applyServer(cached);setState(()=>regionLoading=false);unawaited(homeMetadata.refresh(region).then(applyServer));}
      else{
        setState(()=>regionLoading=appliedRegion!=region||serverKeys.isEmpty);
        final live=await homeMetadata.refresh(region);
        if(!current())return;
        applyServer(live);setState(()=>regionLoading=false);
      }
    }
    if(!current())return;
    final requested=Map<String,String>.of(rows);
    setState(()=>shelves.removeWhere((key,_)=>!requested.containsKey(key)));
    Future<CatalogSnapshot> snapshot(String key,String mode){
      if(brand.key=='all')return engine.catalogSnapshot(key,mode:mode);
      final parts=key.split(':');
      final central=engine.platformMetadata;
      if(central?.configured==true)return central!.catalog(country,brand,parts[0],parts[1],mode:mode);
      final ids=brand.matches(providers).where((p)=>parts[0]=='movie'?p.movie:p.tv).map((p)=>p.id).toList();
      return engine.platformCatalog(ids,parts[0],parts[1],mode:mode);
    }
    // Show cached catalog immediately, then load missing/stale rows in pairs.
    final keys=requested.keys.where((key)=>!key.startsWith('region_')&&(!useHome||!serverKeys.contains(key))).toList();
    final saved=<String,CatalogSnapshot>{};
    for(var i=0;i<keys.length;i+=4){
      if(!current())return;
      await Future.wait(keys.skip(i).take(4).map((key)async{
        try{
          final data=await snapshot(key,'cached');
          if(!current())return;
          saved[key]=data;
          if(data.movies.isNotEmpty)apply(key,data);
        }catch(_){}
      }));
    }
    for(var i=0;i<keys.length;i+=2){
      if(!current())return;
      await Future.wait(keys.skip(i).take(2).map((key)async{
        if(!current()||(!refresh&&saved[key]?.cacheHit==true&&saved[key]?.stale==false))return;
        try{
          final data=await snapshot(key,refresh?'refresh':'normal');
          apply(key,data);
        }catch(_){if(current()&&shelves[key]?.isNotEmpty!=true)setState(()=>failures.add(key));}
      }));
    }
    if(current())setState(()=>busy=false);
  }
  Future<void> refresh() async{
    if(filtered){await loadDirectory(refresh:true);}
    else{await load(refresh:true);unawaited(loadDirectory(refresh:true));}
  }
  void setCategory(String value){
    FocusManager.instance.primaryFocus?.unfocus();
    if(category==value&&tab==0&&!filtered){if(homeScroll.hasClients)homeScroll.jumpTo(0);return;}
    revision++;
    if(homeScroll.hasClients)homeScroll.jumpTo(0);
    setState((){
      category=value;tab=0;platform=PlatformBrand.all;busy=true;failures.clear();
      shelves.removeWhere((key,_)=>!rows.containsKey(key));
    });
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&tab==0&&category==value&&homeScroll.hasClients)homeScroll.jumpTo(0);
    });
    unawaited(load());
  }
  void selectPlatform(PlatformBrand brand){
    if(platform.key==brand.key&&tab==0)return;
    setState((){
      if(brand.key!=platform.key)shelves.clear();
      platform=brand;tab=0;
      category='Home';
    });
    if(homeScroll.hasClients)homeScroll.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&tab==0&&platform.key==brand.key&&homeScroll.hasClients)homeScroll.jumpTo(0);
    });
    unawaited(load());
  }
  List<Movie> unique(Iterable<Movie> items,{int limit=100}){
    final seen=<String>{};
    return items.where((m)=>seen.add(m.id)).take(limit).toList();
  }
  List<Movie> get searchItems{
    return results.where((m)=>switch(searchCategory){
      'Movies'=>!m.episodic,'TV Series'=>m.type=='Series','Anime'=>m.type=='Anime'||m.animeFilm,_=>true,
    }).toList();
  }
  void search(String value){
    debounce?.cancel();
    final n=++searchRevision,term=value.trim();
    final needle=term.toLowerCase();
    setState((){
      searching=term.isNotEmpty;searchFailed=false;
      if(term.isEmpty)searchCategory='All';
      results=term.isEmpty?[]:unique([...shelves.values.expand((x)=>x),...library.recent].where((m)=>m.title.toLowerCase().contains(needle)));
    });
    if(term.isEmpty)return;
    debounce=Timer(const Duration(milliseconds:350),()async{
      var success=false;
      await Future.wait(['trending','series'].map((key)async{
        try{
          final data=await engine.catalog(key,query:term);
          success=true;
          if(mounted&&n==searchRevision)setState(()=>results=unique([...results,...data]));
        }catch(_){}
      }));
      if(mounted&&n==searchRevision)setState((){searching=false;searchFailed=!success;});
    });
  }
  void rememberSearch(){
    final value=query.text.trim();
    if(value.isEmpty)return;
    setState(()=>recent=[value,...recent.where((s)=>s!=value)].take(8).toList());
    unawaited(widget.history.prefs.setStringList('isme-mobile-searches',recent));
  }
  Future<void> open(Movie movie,{BuildContext? routeContext,bool centralTitle=false}) async{
    final target=routeContext??context;
    if(opening)return;
    opening=true;
    FocusManager.instance.primaryFocus?.unfocus();
    if(tab==1)rememberSearch();
    try{
      final resolved=movie.id.startsWith('tmdb:')&&!movie.isEpisode&&
          (centralTitle||filtered&&engine.platformMetadata?.configured==true||serverKeys.any((key)=>shelves[key]?.any((m)=>m.id==movie.id)==true))
        ?await homeMetadata.resolveTitle(movie):await engine.identifyMovie(movie);
      if(!mounted||!target.mounted||ModalRoute.of(target)?.isCurrent!=true)return;
      final episode=EpisodeIdentity.parse(resolved);
      final title=episode?.parent(resolved)??resolved;
      await pushTitleRoute(target,MobileDetails(movie:title,engine:engine,library:library,downloads:downloads),
        resumePlayer:episode==null?null:CinemaPlayer(movie:resolved,engine:engine,history:widget.history));
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Title details are unavailable.')));}
    finally{opening=false;if(mounted)setState((){});}
  }
  Future<void> settings() async{
    final anchor=menuAnchor.currentContext?.findRenderObject();
    final overlay=Navigator.of(context).overlay?.context.findRenderObject();
    if(anchor is! RenderBox||overlay is! RenderBox)return;
    final rect=anchor.localToGlobal(Offset.zero,ancestor:overlay)&anchor.size;
    final country=engine.providerCountry;
    final catalogRegion=CatalogRegion.current(widget.history.prefs);
    await openSupportMenu(context,engine,()=>showMenu<SupportAction>(context:context,
      position:RelativeRect.fromRect(rect,Offset.zero&overlay.size),
      items:supportMenuItems(engine,includeSettings:true,includeMyList:true)),history:widget.history,
      onMyList:() async {await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Scaffold(appBar:AppBar(),body:MyList(store:widget.history.bookmarks,engine:engine,onOpen:(ctx,movie)=>open(movie,routeContext:ctx)))));});
    if(mounted){setState((){if(country!=engine.providerCountry){directory=[];if(filtered){shelves.clear();busy=true;revision++;}}});if(country!=engine.providerCountry)unawaited(loadDirectory(refresh:true));if(catalogRegion!=CatalogRegion.current(widget.history.prefs))changeRegion();}
  }
  Widget chips(List<String> labels,String selected,ValueChanged<String> onChanged)=>SingleChildScrollView(scrollDirection:Axis.horizontal,
    padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[
      for(final label in labels)Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(label:Text(label),selected:label==selected,
        onSelected:(_)=>onChanged(label),showCheckmark:false,labelStyle:TextStyle(color:label==selected?CinemaColors.accent:CinemaColors.ink,fontSize:12),
        selectedColor:const Color(0x333F3124),side:BorderSide(color:label==selected?CinemaColors.accent:const Color(0x335F5A55)))),
    ]));
  Widget heading(String title)=>Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:8),
    child:Text(title,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w700)));
  List<Movie> get continued=>library.recent.where((m)=>belongsToCategory(m,category,
    shelves.values.expand((row)=>row))).toList();
  Widget shelf(String title,List<Movie> items)=>Padding(padding:const EdgeInsets.only(bottom:18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    heading(title),
    const SizedBox(height:5),
    LayoutBuilder(builder:(ctx,box){
      final width=(box.maxWidth/3.35).clamp(92.0,142.0).toDouble();
      final ranked=isRankedSection(title);
      return SizedBox(height:width*1.5+23,child:ListView.separated(
        key:PageStorageKey('mobile-$category-${platform.key}-$title'),scrollDirection:Axis.horizontal,
        padding:const EdgeInsets.symmetric(horizontal:16),itemCount:items.length,
        separatorBuilder:(_,__)=>const SizedBox(width:10),
        itemBuilder:(_,i)=>SizedBox(width:ranked?width*1.52:width,child:MobilePoster(movie:items[i],engine:engine,rank:ranked?i+1:null,onTap:()=>open(items[i])))));
    }),
  ]));
  Widget resumeShelf(){
    final items=continued;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      heading('Continue watching'),
      const SizedBox(height:6),
      SizedBox(height:130,child:ListView.separated(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),
        itemCount:items.length,separatorBuilder:(_,__)=>const SizedBox(width:10),itemBuilder:(_,i){
          final m=items[i],progress=library.fraction(items[i]);
          return SizedBox(width:158,child:InkWell(onTap:()=>open(m),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            AspectRatio(aspectRatio:16/9,child:ClipRRect(borderRadius:BorderRadius.circular(8),child:Stack(fit:StackFit.expand,children:[
              CinemaArt(m.art,cacheWidth:480),const Center(child:Icon(Icons.play_circle_outline,size:32)),
              if(progress!=null)Align(alignment:Alignment.bottomCenter,child:LinearProgressIndicator(value:progress,minHeight:3)),
            ]))),
            const SizedBox(height:5),Text(resumeTitle(m),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12)),
            Text('${library.history.position(m).inMinutes} min watched',style:const TextStyle(fontSize:10,color:CinemaColors.muted)),
          ])));
        })),
    ]);
  }
  Widget platforms()=>PlatformRail(providers:[...directory,...artwork],selected:platform,onSelected:selectPlatform,onUp:(){},onDown:(){},tv:false);
  Widget home(){
    final candidates=rows.keys.expand((k)=>shelves[k]??<Movie>[]);
    final picked=filtered?unique(candidates,limit:4):featuredToday(candidates);
    final featured=picked.isEmpty?unique(candidates,limit:4):picked;
    return RefreshIndicator(onRefresh:refresh,child:CustomScrollView(key:const PageStorageKey('mobile-home'),controller:homeScroll,physics:const AlwaysScrollableScrollPhysics(),slivers:[
      if(!filtered&&!mainHome)SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.fromLTRB(16,10,16,0),
        child:Text(category,key:const ValueKey('mobile-catalog-heading'),style:const TextStyle(fontSize:25,fontWeight:FontWeight.w800)))),
      if(featured.isNotEmpty)SliverToBoxAdapter(child:_Featured(key:PageStorageKey('$category:${platform.key}'),movies:featured,onOpen:open,featureLabel:filtered?'':categoryFeature(category))),
      if(busy&&featured.isEmpty)SliverToBoxAdapter(child:CatalogHeroSkeleton(height:(MediaQuery.sizeOf(context).height*(MediaQuery.orientationOf(context)==Orientation.landscape ? .64 : .43)).clamp(210.0,370.0).toDouble())),
      if(busy&&!mainHome&&featured.isNotEmpty)const SliverToBoxAdapter(child:LinearProgressIndicator(minHeight:2)),
      if(filtered)SliverToBoxAdapter(child:platforms()),
      if(continued.isNotEmpty)SliverToBoxAdapter(child:resumeShelf()),
      if(mainHome)SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:HomeRegionSelector(prefs:widget.history.prefs,onChanged:changeRegion,loading:regionLoading))),
      if(filtered)SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.fromLTRB(16,4,16,12),child:Row(children:[
        Expanded(child:Text('Explore ${platform.name}',style:const TextStyle(fontSize:20,fontWeight:FontWeight.w700))),
        TextButton(onPressed:()=>selectPlatform(PlatformBrand.all),child:const Text('Clear')),
      ]))),
      if(!busy&&featured.isEmpty)SliverToBoxAdapter(child:MobileEmpty(
        filtered?(failures.isNotEmpty?'Platform catalog unavailable':'No titles available'):'Nothing to show yet',
        platformBusy?'Loading availability…':'Try refreshing, or choose another collection.',
        retry:refresh)),
      for(final entry in rows.entries)
        if(shelves[entry.key]?.isNotEmpty==true)SliverToBoxAdapter(child:shelf(entry.value,shelves[entry.key]!))
        else if(busy&&(!entry.key.startsWith('region_')||regionLoading))SliverToBoxAdapter(child:CatalogShelfSkeleton(title:loadingShelfTitle(entry.key,entry.value),ranked:weeklySectionKeys.contains(entry.key)))
        else if((mainHome||filtered)&&failures.contains(entry.key))SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:TextButton(onPressed:refresh,child:Text('Retry ${entry.value}')))),
      if(mainHome)SliverToBoxAdapter(child:platforms()),
      if(!filtered&&!mainHome&&!busy&&failures.isNotEmpty)SliverToBoxAdapter(child:Padding(
        padding:const EdgeInsets.fromLTRB(16,8,16,22),child:Align(alignment:Alignment.centerLeft,
          child:TextButton(onPressed:refresh,
            child:const Text('Retry catalog'))))),
    ]));
  }
  void browse(DiscoveryTile tile){
    final region=CatalogRegion.current(widget.history.prefs);
    openDiscovery(tile.name,collections:tile.collections,regional:tile.collections.contains('region_movies')?()=>regionalTitles(region):null);
  }
  Future<List<Movie>> regionalTitles(String region)async{
    final data=homeMetadata.cached(region)??await homeMetadata.refresh(region);
    if(data==null)throw StateError('Regional catalog unavailable');
    final rows=HomeMetadataAdapter.snapshots(data);
    return unique([...(rows['region_movies']?.movies??[]),...(rows['region_tv']?.movies??[])]);
  }
  void browsePlatform(PlatformBrand brand){
    if(brand.key!='all')openDiscovery(brand.name,brand:brand);
  }
  Future<void> openDiscovery(String title,{List<String> collections=const [],PlatformBrand? brand,Future<List<Movie>> Function()? regional}) async{
    searchFocus.unfocus();
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MobileDiscoveryCatalog(
      title:title,engine:engine,collections:collections,brand:brand,providers:directory,regional:regional,
      onOpen:(ctx,movie)=>open(movie,routeContext:ctx,centralTitle:regional!=null||brand!=null&&engine.platformMetadata?.configured==true))));
  }
  void clearRecent(){
    setState(()=>recent=[]);
    unawaited(widget.history.prefs.remove('isme-mobile-searches'));
  }
  Map<String,String> get categoryArtwork{
    final region=CatalogRegion.current(widget.history.prefs),name=regionalDiscoveryNames[region];
    final result=<String,String>{...discoveryArtwork};
    if(name!=null){
      final data=homeMetadata.cached(region);
      final rows=data==null?<String,CatalogSnapshot>{}:HomeMetadataAdapter.snapshots(data);
      final image=discoveryBackdrop([...(rows['region_movies']?.movies??[]),...(rows['region_tv']?.movies??[])]);
      if(image!=null)result[name]=image;
    }
    for(final entry in discoveryArtworkKeys.entries){
      final image=discoveryBackdrop(shelves[entry.value]??const []);
      if(image!=null)result.putIfAbsent(entry.key,()=>image);
    }
    return result;
  }
  Future<void> loadDiscoveryArtwork() async{
    if(loadingDiscoveryArtwork)return;
    loadingDiscoveryArtwork=true;
    try{
      final entries=discoveryArtworkKeys.entries.toList();
      for(var i=0;i<entries.length;i+=2){
        if(!mounted)return;
        await Future.wait(entries.skip(i).take(2).map((entry)async{
          if(categoryArtwork.containsKey(entry.key))return;
          try{
            final cached=await engine.catalogSnapshot(entry.value,mode:'cached');
            if(!mounted)return;
            final image=discoveryBackdrop(cached.movies);
            if(image!=null){
              setState(()=>discoveryArtwork[entry.key]=image);
              return;
            }
            if(categoryArtwork.containsKey(entry.key))return;
            final live=await engine.catalogSnapshot(entry.value);
            if(!mounted)return;
            final backdrop=discoveryBackdrop(live.movies);
            if(backdrop!=null)setState(()=>discoveryArtwork[entry.key]=backdrop);
          }catch(_){/* Keep the category usable when artwork is unavailable. */}
        }));
      }
      final region=CatalogRegion.current(widget.history.prefs),name=regionalDiscoveryNames[region];
      if(mounted&&name!=null&&categoryArtwork[name]==null){
        try{final titles=await regionalTitles(region);if(mounted&&region==CatalogRegion.current(widget.history.prefs)){
          final image=discoveryBackdrop(titles);if(image!=null)setState(()=>discoveryArtwork[name]=image);
        }}catch(_){}
      }
    }finally{loadingDiscoveryArtwork=false;}
  }
  Widget discoveryHeading(String title)=>Padding(padding:const EdgeInsets.fromLTRB(16,0,16,12),
    child:Text(title,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w700)));
  Widget discovery()=>ListView(
    key:const PageStorageKey('mobile-discovery'),
    padding:const EdgeInsets.only(top:16,bottom:24),
    children:[
      if(recent.isNotEmpty)...[
        Padding(padding:const EdgeInsets.fromLTRB(16,0,16,0),child:Row(children:[
          const Expanded(child:Text('Recent searches',style:TextStyle(fontSize:19,fontWeight:FontWeight.w700))),
          TextButton(onPressed:clearRecent,child:const Text('Clear')),
        ])),
        Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Wrap(spacing:8,runSpacing:4,children:[
          for(final value in recent.take(4))ActionChip(avatar:const Icon(Icons.history,size:16),
            label:Text(value,maxLines:1,overflow:TextOverflow.ellipsis),onPressed:(){query.text=value;search(value);}),
        ])),
        const SizedBox(height:28),
      ],
      discoveryHeading('Browse categories'),
      Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:DiscoveryCategoryList(tiles:mobileCategoriesFor(CatalogRegion.current(widget.history.prefs)),backdrops:categoryArtwork,onSelected:browse)),
      const SizedBox(height:28),
      discoveryHeading('Browse genres'),
      Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:DiscoveryGrid(tiles:mobileGenres,onSelected:browse)),
      const SizedBox(height:28),
      PlatformRail(providers:[...directory,...artwork],selected:PlatformBrand.all,onSelected:browsePlatform,onUp:(){},onDown:(){},tv:false),
    ]);
  Widget searchPage(){
    final empty=query.text.trim().isEmpty;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,8,16,8),child:TextField(
        key:const ValueKey('mobile-search-field'),focusNode:searchFocus,controller:query,onChanged:search,
        onSubmitted:(_){rememberSearch();searchFocus.unfocus();},textInputAction:TextInputAction.search,
        decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'Movies, series, anime…',
          suffixIcon:empty?null:IconButton(tooltip:'Clear search',onPressed:(){query.clear();search('');searchFocus.unfocus();},icon:const Icon(Icons.close))))),
      if(!empty)chips(const ['All','Movies','TV Series','Anime'],searchCategory,(v)=>setState(()=>searchCategory=v)),
      if(searching)const LinearProgressIndicator(minHeight:2),
      Expanded(child:empty?discovery():searchItems.isEmpty?MobileEmpty(searching?'Searching…':'No titles found',
        searchFailed?'Search unavailable. Try again.':'Try another title or category.'):MobileGrid(movies:searchItems,engine:engine,onOpen:open,controller:searchScroll)),
    ]);
  }
  static const navIcons=<String,IconData>{
    'Home':Icons.home_outlined,
    'Search':Icons.search_rounded,
    'Add-ons':Icons.extension_outlined,
    'Downloads':Icons.download_outlined,
  };
  Widget navItem(String label){
    final active=(switch(label){'Home'=>0,'Search'=>1,'Downloads'=>3,_=>2})==tab;
    final color=active?CinemaColors.accent:CinemaColors.muted;
    return Semantics(
      selected:active,button:true,label:label,
      child:InkWell(
        key:ValueKey('mobile-nav-$label'),onTap:(){
          if(label=='Home'){setCategory('Home');}
          else if(label=='Search'){showSearch();}
          else{searchFocus.unfocus();setState(()=>tab=label=='Downloads'?3:2);}
        },
        borderRadius:BorderRadius.circular(12),
        child:ConstrainedBox(constraints:const BoxConstraints(minHeight:54,minWidth:48),
          child:Padding(padding:const EdgeInsets.symmetric(vertical:5,horizontal:2),
            child:Column(mainAxisSize:MainAxisSize.min,mainAxisAlignment:MainAxisAlignment.center,children:[
              AnimatedContainer(
                duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:160),
                padding:const EdgeInsets.symmetric(horizontal:22,vertical:4),
                decoration:BoxDecoration(
                  color:active?const Color(0x22F3A369):Colors.transparent,
                  borderRadius:BorderRadius.circular(16)),
                child:Icon(navIcons[label],size:22,color:color)),
              const SizedBox(height:2),
              Text(label,maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
                style:TextStyle(fontSize:12,color:color,fontWeight:active?FontWeight.w600:FontWeight.w400)),
            ])))));
  }
  Widget bottomNav()=>Material(
    key:const ValueKey('mobile-bottom-nav'),
    color:CinemaColors.canvas,
    child:SafeArea(top:false,child:DecoratedBox(
      decoration:const BoxDecoration(border:Border(top:BorderSide(color:Color(0x1FFFFFFF)))),
      child:Padding(padding:const EdgeInsets.fromLTRB(4,3,4,3),child:Row(children:[
        for(final label in navigation)Expanded(child:navItem(label)),
      ])))));
  Widget sideNav()=>Material(
    key:const ValueKey('mobile-side-nav'),
    color:CinemaColors.canvas,
    child:Container(width:76,decoration:const BoxDecoration(
      border:Border(right:BorderSide(color:Color(0x1FFFFFFF)))),
      child:ListView(padding:const EdgeInsets.symmetric(horizontal:4,vertical:4),children:[
        for(final label in navigation)navItem(label),
      ])));
  void showSearch(){
    if(tab==1)return;
    searchFocus.unfocus();
    setState(()=>tab=1);
    unawaited(loadDiscoveryArtwork());
  }
  bool backToHome(){
    if(tab==1&&query.text.trim().isNotEmpty){query.clear();search('');searchFocus.unfocus();return true;}
    if(tab!=0||!mainHome){setCategory('Home');return true;}
    return false;
  }
  @override Widget build(BuildContext context){
    final manager=downloads;
    final page=tab==3&&manager!=null?OfflinePage(manager:manager,play:playAndroidOffline,standalone:false):tab==2?const AddonScreen():tab==1?searchPage():home();
    final landscape=MediaQuery.orientationOf(context)==Orientation.landscape;
    final keyboard=MediaQuery.viewInsetsOf(context).bottom>0;
    final content=Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,2,8,2),child:Row(children:[
        Expanded(child:Row(children:[const Flexible(child:Wordmark(size:26)),const SizedBox(width:6),VersionPill(version:engine.appVersion)])),
        PresenceIndicator(compact:MediaQuery.sizeOf(context).width<360,color:CinemaColors.muted),
        IconButton(key:menuAnchor,tooltip:'Menu',onPressed:settings,icon:const Icon(Icons.more_vert)),
      ])),
      SystemNotice(prefs:widget.history.prefs,onReport:()=>showReportProblem(context,engine,seller:true)),
      Expanded(child:PageStorage(bucket:pageStorage,child:KeyedSubtree(key:ValueKey('$tab:$category:${platform.key}'),child:page))),
      if(manager!=null&&tab!=3&&!keyboard)OfflineTray(manager:manager,onOpen:()=>setState(()=>tab=3)),
    ]);
    return HomeBackGuard(locationKey:'$tab:$category:${platform.key}',navigateHome:backToHome,
      child:Scaffold(
      body:SafeArea(bottom:landscape||keyboard,child:Row(children:[
        if(landscape&&!keyboard)sideNav(),
        Expanded(child:content),
      ])),
      bottomNavigationBar:landscape||keyboard?null:bottomNav(),
    ));
  }
}
class _Featured extends StatefulWidget{
  final List<Movie> movies;
  final ValueChanged<Movie> onOpen;
  final String featureLabel;
  const _Featured({super.key,required this.movies,required this.onOpen,this.featureLabel=''});
  @override State<_Featured> createState()=>_FeaturedState();
}
class _FeaturedState extends State<_Featured>{
  final controller=PageController();int index=0;
  @override void didUpdateWidget(covariant _Featured old){
    super.didUpdateWidget(old);
    if(index>=widget.movies.length){
      index=0;WidgetsBinding.instance.addPostFrameCallback((_){if(mounted&&controller.hasClients)controller.jumpToPage(0);});
    }
  }
  @override void dispose(){controller.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final size=MediaQuery.sizeOf(context),landscape=size.width>size.height;
    final height=(size.height*(landscape ? .64 : .43)).clamp(210.0,370.0).toDouble();
    return Padding(padding:const EdgeInsets.fromLTRB(16,12,16,12),child:Column(children:[
      SizedBox(height:height,child:ClipRRect(borderRadius:BorderRadius.circular(12),child:PageView.builder(
        controller:controller,itemCount:widget.movies.length,onPageChanged:(i)=>setState(()=>index=i),itemBuilder:(ctx,i){
          final m=widget.movies[i];
          return Stack(fit:StackFit.expand,children:[
            CinemaArt(m.art,cacheWidth:960),
            const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
              colors:[Colors.transparent,Color(0x22000000),Color(0xEE11110F)],stops:[0,.35,1]))),
            Align(alignment:Alignment.bottomLeft,child:Padding(padding:const EdgeInsets.all(16),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
              if(widget.featureLabel.isNotEmpty)Padding(padding:const EdgeInsets.only(bottom:5),child:Text(widget.featureLabel,style:const TextStyle(color:CinemaColors.accent,fontSize:10,letterSpacing:1.2,fontWeight:FontWeight.w700))),
              Text(m.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:27,fontWeight:FontWeight.w800,height:1.1)),
              const SizedBox(height:6),Text(m.metadata,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:CinemaColors.muted,fontSize:11)),
              if(m.description.isNotEmpty&&!landscape)Padding(padding:const EdgeInsets.only(top:5),child:Text(m.description,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11))),
              const SizedBox(height:12),FilledButton.icon(onPressed:()=>widget.onOpen(m),icon:const Icon(Icons.play_arrow),label:Text(m.episodic?'Episodes':'Watch now')),
            ]))),
          ]);
        }))),
      const SizedBox(height:9),
      Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        for(var i=0;i<widget.movies.length;i++)Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:AnimatedContainer(
          duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:180),
          width:i==index?15:5,height:5,decoration:BoxDecoration(borderRadius:BorderRadius.circular(4),color:i==index?CinemaColors.accent:CinemaColors.muted))),
      ]),
    ]));
  }
}

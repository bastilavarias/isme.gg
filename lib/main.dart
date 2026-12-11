import 'source_availability.dart';
import 'performance_recovery.dart';
import 'presence.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'design.dart';
import 'cinema_shelf.dart';
import 'engine.dart';
import 'player.dart';
import 'platform_pill.dart';
import 'search_page.dart';
import 'series_page.dart';
import 'platform_rail.dart';
import 'mobile/mobile_home.dart';
import 'support_menu.dart';
import 'system_notice.dart';
import 'home_sections.dart';
import 'catalog_skeleton.dart';
import 'category_catalog.dart';
import 'back_navigation.dart';
import 'next_episode.dart';
import 'bookmark_button.dart';
import 'my_list.dart';
import 'app_preferences.dart';
import 'profile_store.dart';
import 'platform_metadata.dart';
import 'profile_selector.dart';
import 'catalog_region.dart';
import 'home_metadata_adapter.dart';
import 'metadata_home.dart';
import 'whats_new/whats_new_controller.dart';
import 'offline_transport.dart';

@pragma('vm:entry-point')
Future<void> offlineWorkerMain() => runAndroidOfflineWorker();

void main(){ WidgetsFlutterBinding.ensureInitialized(); PaintingBinding.instance.imageCache.maximumSizeBytes=48*1024*1024; PaintingBinding.instance.imageCache.maximumSize=120; runApp(const PresenceScope(child:IsmeApp())); }
class IsmeApp extends StatefulWidget {
  const IsmeApp({super.key});
  @override State<IsmeApp> createState()=>_IsmeAppState();
}
class _IsmeAppState extends State<IsmeApp> {
  NativeEngine? engine; History? history; SharedPreferences? prefs; String? error;
  @override void initState(){super.initState();HardwareKeyboard.instance.addHandler(_navigationSound);boot();}
  bool _navigationSound(KeyEvent event){
    final h=history;
    if(engine?.tv==true&&h!=null&&AppPreferences.sounds(h.prefs)&&event is KeyDownEvent&&
      const [LogicalKeyboardKey.arrowLeft,LogicalKeyboardKey.arrowRight,LogicalKeyboardKey.arrowUp,LogicalKeyboardKey.arrowDown].contains(event.logicalKey)){
      unawaited(SystemSound.play(SystemSoundType.click).catchError((Object _){}));
    }
    return false;
  }
  Future<void> boot() async {
    final e=NativeEngine();
    // Hold automatic update prompts throughout boot and the release modal.
    await e.setSupportUiActive(true);
    try {
      await e.connect(); await e.restoreMetadataCredential();
      final local=await SharedPreferences.getInstance();
      await ProfileStore(local).initialize();
      e.platformMetadata=PlatformMetadata(local);
      final country=AppPreferences.region(local);
      if(RegExp(r'^[A-Z]{2}$').hasMatch(country))e.providerCountry=country;
      if(!mounted){await e.setSupportUiActive(false);e.dispose();return;}
      setState((){engine=e;prefs=local;error=null;});
    }
    catch(err){await e.setSupportUiActive(false);e.dispose();if(mounted)setState(()=>error=err.toString());}
  }
  @override void dispose(){HardwareKeyboard.instance.removeHandler(_navigationSound);engine?.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>MaterialApp(debugShowCheckedModeBanner:false,theme:cinemaTheme(),title:'isme.gg',
    home:engine==null?Scaffold(body:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Wordmark(size:48),const SizedBox(height:24),
      if(error==null)const CircularProgressIndicator() else ...[Text(error!),TextButton(onPressed:(){setState(()=>error=null);boot();},child:const Text('Retry'))]
    ]))):ProfileSelector(prefs:prefs!,tv:engine!.tv,
      deleteData:(id)=>SqliteLibraryPersistence(profileId:id).clearProfile(),
      open:(profile)async{
        final storage=SqliteLibraryPersistence(profileId:profile.profileId);
        final h=await History.open(profile,persistence:storage);
        history=h;
        return ProfileSession(
          reset:()async{await h.retire();await storage.clearProfile();},
          close:h.retire,
          child:PerformanceRecoveryGate(profile:profile,clear:profile.clearTemporary,
            child:WhatsNewGate(engine:engine!,prefs:profile,child:deviceHome(engine!,h))));
      }));
}
/// Device classification comes from Android's UI mode, not screen orientation.
Widget deviceHome(NativeEngine engine,History history)=>engine.tv?CinemaHome(engine:engine,history:history):MobileHome(engine:engine,history:history);
class Wordmark extends StatelessWidget {
  final double size;const Wordmark({super.key,this.size=24});
  @override Widget build(BuildContext context)=>Text.rich(TextSpan(style:TextStyle(fontSize:size,fontWeight:FontWeight.w800,letterSpacing:-1.2,color:CinemaColors.ink),children:const [TextSpan(text:'isme'),TextSpan(text:'.gg',style:TextStyle(color:Color(0xFFFF8617)))]));
}
class CinemaHome extends StatefulWidget {
  final NativeEngine engine;final History history;
  const CinemaHome({super.key,required this.engine,required this.history});
  @override State<CinemaHome> createState()=>_CinemaHomeState();
}
class _CinemaHomeState extends State<CinemaHome> {
  String section='Home';
  bool openingTitle=false;
  final verifiedWeekly=<String>{};
  late final homeMetadata=HomeMetadataAdapter(widget.history.prefs);
  String? appliedRegion;
  bool regionLoading=false;
  final serverKeys=<String>{};
  void changeRegion(){if(mounted)unawaited(load());}
  String? featuredId;
  bool get mainHome=>section=='Home'&&!filtered;
  PlatformBrand platform=PlatformBrand.all;
  List<WatchProvider> platformDirectory=[],platformArtwork=[];
  final platformStatusFocus=FocusNode(debugLabel:'Platform catalog action');
  bool platformBusy=false;
  int platformGeneration=0;
  String? platformError;
  bool get filtered=>section=='Home'&&platform.key!='all';
  final platformRailKey=GlobalKey<PlatformRailState>();
  Map<String,String> get collections{
    if(filtered){
      final prefix='platform:${platform.key}:';
      final matching=platform.matches(platformDirectory);
      final central=engine.platformMetadata?.configured==true;
      final movies=central||matching.any((p)=>p.movie),tv=central||matching.any((p)=>p.tv);
      return {
        if(tv&&platform.key=='crunchyroll')'${prefix}tv:anime':'Popular anime',
        if(movies)'${prefix}movie:popular':'Popular movies',
        if(tv&&platform.key!='crunchyroll')'${prefix}tv:popular':'Popular series',
        if(movies)'${prefix}movie:recent':'Recently released movies',
        if(tv)'${prefix}tv:recent':'Recently released series',
        if(movies)'${prefix}movie:rated':'Top rated movies',
        if(tv)'${prefix}tv:rated':'Top rated series',
      };
    }
    final region=appliedRegion??CatalogRegion.current(widget.history.prefs);
    return {
      ...categorySections(section,verifiedWeekly,region:region),
      if(mainHome&&region!='GLOBAL')'region_movies':'Movies from ${CatalogRegion.labels[region]}',
      if(mainHome&&region!='GLOBAL')'region_tv':'TV from ${CatalogRegion.labels[region]}',
    };
  }
  Future<CatalogSnapshot> shelfSnapshot(String key,{String mode='normal',String? country}) async {
    if(!key.startsWith('platform:'))return engine.catalogSnapshot(key,mode:mode);
    final parts=key.split(':');
    final brand=PlatformBrand.brands.firstWhere((p)=>p.key==parts[1]);
    final kind=parts[2],row=parts[3];
    final central=engine.platformMetadata;
    if(central?.configured==true)return central!.catalog(country??engine.providerCountry,brand,kind,row,mode:mode);
    final ids=brand.matches(platformDirectory).where((p)=>kind=='movie'?p.movie:p.tv).map((p)=>p.id).toList();
    return engine.platformCatalog(ids,kind,row,mode:mode);
  }
  Future<void> loadPlatforms({bool force=false}) async {
    final run=++platformGeneration;
    setState((){platformBusy=true;platformError=null;});
    try{
      final cached=await engine.watchPlatforms(mode:'cached');
      if(!mounted||run!=platformGeneration)return;
      if(cached.isNotEmpty)setState(()=>platformDirectory=cached);
      final live=await engine.watchPlatforms(mode:force?'refresh':'normal');
      if(!mounted||run!=platformGeneration)return;
      setState(()=>platformDirectory=live);
    }catch(_){
      if(mounted&&run==platformGeneration)setState(()=>platformError='Platform listings could not refresh.');
    }finally{
      if(mounted&&run==platformGeneration)setState(()=>platformBusy=false);
    }
    if(mounted&&run==platformGeneration&&filtered)await load(force:force);
    // Artwork for services not available locally is fetched separately; it
    // cannot turn a global logo into a regional availability claim.
    if(!mounted||run!=platformGeneration)return;
    try{
      final artwork=await engine.watchPlatforms(artworkOnly:true,mode:'cached');
      if(!mounted||run!=platformGeneration)return;
      if(artwork.isNotEmpty)setState(()=>platformArtwork=artwork);
      final live=await engine.watchPlatforms(artworkOnly:true,mode:'normal');
      if(mounted&&run==platformGeneration)setState(()=>platformArtwork=live);
    }catch(_){}
  }
  void selectPlatform(PlatformBrand next){
    if(platform.key==next.key)return;
    catalogGeneration++;
    setState((){
      platform=next;failures.clear();featuredId=null;rowKeys.clear();
      // SQLite retains recent platform results; keep only the selected
      // platform's shelves in the Dart heap.
      shelves.removeWhere((key,_)=>key.startsWith('platform:')&&!key.startsWith('platform:${next.key}:'));
    });
    selected.value=collections.keys.expand((k)=>shelves[k]??<Movie>[]).firstOrNull;
    if(homeScroll.hasClients)homeScroll.jumpTo(0);
    load();
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!mounted||searching||platform.key!=next.key||ModalRoute.of(context)?.isCurrent!=true)return;
      if(homeScroll.hasClients)homeScroll.jumpTo(0);
      if(engine.tv){
        if(filtered)platformRailKey.currentState?.focusRemembered();
        else homeNav.requestFocus();
      }
    });
  }
  void focusFirstShelf(){
    final rows=visibleRows;
    if(rows.isNotEmpty)rowKeys[rows.first]?.currentState?.focusRemembered();
    else if(platformStatusFocus.context!=null)platformStatusFocus.requestFocus();
    else if(mainHome||filtered)platformRailKey.currentState?.focusRemembered();
  }
  List<Movie> get continued=>widget.history.movies().where((m)=>belongsToCategory(m,section,
    shelves.values.expand((row)=>row))).toList();
  final shelves=<String,List<Movie>>{}, failures=<String,String>{};
  final selected=ValueNotifier<Movie?>(null);
  final search=TextEditingController();
  final homeScroll=ScrollController(keepScrollOffset:false);
  final homeNav=FocusNode(debugLabel:'Home'), searchNav=FocusNode(debugLabel:'Search'),
    menuNav=FocusNode(debugLabel:'Menu'), heroFocus=FocusNode(debugLabel:'Hero watch'), reportFocus=FocusNode(debugLabel:'Report seller'), hideNoticeFocus=FocusNode(debugLabel:'Hide notice');
  final movieNav=FocusNode(debugLabel:'Movies'),seriesNav=FocusNode(debugLabel:'TV Series'),animeNav=FocusNode(debugLabel:'Anime'),pinoyNav=FocusNode(debugLabel:'Pinoy');
  final myListNav=FocusNode(debugLabel:'My List');
  final contentRegionFocus=FocusNode(debugLabel:'Content region');
  bool openingList=false;
  FocusNode get sectionNav=>switch(section){'Movies'=>movieNav,'Series'=>seriesNav,'Anime'=>animeNav,'Pinoy'=>pinoyNav,_=>homeNav};
  final rowKeys=<String,GlobalKey<CinemaShelfState>>{};
  final menuAnchor=GlobalKey();
  final searchPageKey=GlobalKey<CinemaSearchPageState>();
  List<String> get visibleRows=>[
    if(continued.isNotEmpty)'Continue watching',
    for(final entry in collections.entries)if(shelves[entry.key]?.isNotEmpty==true)entry.value,
  ];
  Duration get motion=>MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:300);
  void scrollTop(){
    if(!homeScroll.hasClients)return;
    if(motion==Duration.zero){homeScroll.jumpTo(0);}else{homeScroll.animateTo(0,duration:motion,curve:Curves.easeOutCubic);}
  }
  void revealRow(String name){
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!mounted||searching)return;
      final ctx=rowKeys[name]?.currentContext;
      if(ctx==null||!(rowKeys[name]?.currentState?.hasActiveFocus??false))return;
      Scrollable.ensureVisible(ctx,alignment:0.13,duration:motion,curve:Curves.easeOutCubic);
    });
  }
  void moveRow(String name,bool down){
    final rows=visibleRows;final i=rows.indexOf(name)+(down?1:-1);
    if(i<0){if(filtered){platformRailKey.currentState?.focusRemembered();}else{focusHero();}return;}
    if(i<rows.length){rowKeys[rows[i]]?.currentState?.focusRemembered();}
    else if(mainHome){platformRailKey.currentState?.focusRemembered();}
    else if(platformStatusFocus.context!=null){platformStatusFocus.requestFocus();}
  }
  void focusHero(){
    scrollTop();
    if(heroFocus.context!=null){heroFocus.requestFocus();}
    else if(filtered){platformRailKey.currentState?.focusRemembered();}
    else if(visibleRows.isNotEmpty||platformStatusFocus.context!=null){focusFirstShelf();}
    else if(mainHome){platformRailKey.currentState?.focusRemembered();}
    else{sectionNav.requestFocus();}
  }
  KeyEventResult navKeys(FocusNode node,KeyEvent event){
    if(!engine.tv||event is! KeyDownEvent&&event is! KeyRepeatEvent)return KeyEventResult.ignored;
    final key=event.logicalKey;
    if(key==LogicalKeyboardKey.select||key==LogicalKeyboardKey.enter||key==LogicalKeyboardKey.numpadEnter){
      if(event is! KeyDownEvent)return KeyEventResult.handled;
      if(homeNav.hasFocus){showSection('Home');return KeyEventResult.handled;}
      if(movieNav.hasFocus){showSection('Movies');return KeyEventResult.handled;}
      if(seriesNav.hasFocus){showSection('Series');return KeyEventResult.handled;}
      if(animeNav.hasFocus){showSection('Anime');return KeyEventResult.handled;}
      if(pinoyNav.hasFocus){showSection('Pinoy');return KeyEventResult.handled;}
      if(searchNav.hasFocus){showSearch();return KeyEventResult.handled;}
      if(myListNav.hasFocus){showMyList();return KeyEventResult.handled;}
      if(menuNav.hasFocus){openNavMenu();return KeyEventResult.handled;}
    }
    if(key==LogicalKeyboardKey.arrowDown){
      if(menuNav.hasFocus&&SystemNotice.visible(widget.history.prefs)&&reportFocus.context!=null){reportFocus.requestFocus();return KeyEventResult.handled;}
      if(searching){searchPageKey.currentState?.focusKeyboard();}
      else{focusHero();}
      return KeyEventResult.handled;
    }
    if(key==LogicalKeyboardKey.arrowLeft||key==LogicalKeyboardKey.arrowRight){
      final nodes=[homeNav,searchNav,myListNav,movieNav,seriesNav,animeNav,pinoyNav,menuNav];
      final current=nodes.indexWhere((n)=>n.hasFocus);
      if(current>=0){nodes[(current+(key==LogicalKeyboardKey.arrowRight?1:-1)).clamp(0,nodes.length-1).toInt()].requestFocus();return KeyEventResult.handled;}
    }
    return KeyEventResult.ignored;
  }
  KeyEventResult heroKeys(FocusNode node,KeyEvent event){
    if(!engine.tv||event is! KeyDownEvent&&event is! KeyRepeatEvent)return KeyEventResult.ignored;
    if(event.logicalKey==LogicalKeyboardKey.arrowUp){sectionNav.requestFocus();scrollTop();return KeyEventResult.handled;}
    if(event.logicalKey==LogicalKeyboardKey.arrowDown){
      if(filtered){platformRailKey.currentState?.focusRemembered();}
      else if(mainHome&&contentRegionFocus.context!=null){contentRegionFocus.requestFocus();}
      else{focusFirstShelf();}
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
  Timer? debounce;int generation=0, catalogGeneration=0;bool searching=false;bool loading=true;bool searchBusy=false;List<Movie> results=[];String? searchError;
  NativeEngine get engine=>widget.engine;
  @override void initState(){super.initState();load();loadPlatforms();}
  Future<void> load({bool force=false}) async {
    final run=++catalogGeneration;
    final region=CatalogRegion.current(widget.history.prefs),useHome=mainHome,country=engine.providerCountry;
    if(!useHome){
      for(final key in serverKeys){shelves.remove(key);verifiedWeekly.remove(key);}
      serverKeys.clear();appliedRegion=null;regionLoading=false;
    }
    bool current()=>mounted&&run==catalogGeneration&&(!filtered||country==engine.providerCountry);
    void apply(String key,CatalogSnapshot snapshot){
      if(!current()||(useHome&&serverKeys.contains(key)))return;
      final items=filtered?snapshot.movies:sectionMovies(key,snapshot);
      final row=rowKeys[collections[key]]?.currentState;
      // Keep the focused rail stable while an API refresh finishes.
      if(row?.hasActiveFocus==true&&shelves[key]?.isNotEmpty==true)return;
      setState((){if(!filtered)rememberWeekly(verifiedWeekly,key,snapshot);shelves[key]=items;});
      if(selected.value!=null&&!collections.keys.any((k)=>shelves[k]?.any((m)=>m.id==selected.value!.id)==true)&&
        !rowKeys.values.any((k)=>k.currentState?.hasActiveFocus==true)){
        selected.value=collections.keys.expand((k)=>shelves[k]??<Movie>[]).firstOrNull;
      }
      if(selected.value==null&&items.isNotEmpty)selected.value=items.first;
    }
    setState((){loading=true;failures.clear();});
    void applyServer(MetadataHome? data){
      if(!current()||!useHome||data==null||data.region!=region)return;
      final snapshots=HomeMetadataAdapter.snapshots(data);
      if(snapshots.isEmpty)return;
      final focused=collections.keys.where((key)=>rowKeys[collections[key]]?.currentState?.hasActiveFocus==true).firstOrNull;
      setState((){
        if(appliedRegion!=region){for(final key in ['region_movies','region_tv']){serverKeys.remove(key);shelves.remove(key);}}
        appliedRegion=region;
        final allowed=collections;
        shelves.removeWhere((key,_)=>!allowed.containsKey(key));
        serverKeys.removeWhere((key)=>!allowed.containsKey(key));
        for(final entry in snapshots.entries){
          if(!allowed.containsKey(entry.key))continue;
          serverKeys.add(entry.key);rememberWeekly(verifiedWeekly,entry.key,entry.value);
          shelves[entry.key]=sectionMovies(entry.key,entry.value);failures.remove(entry.key);
        }
      });
      final picks=collections.keys.expand((key)=>shelves[key]??<Movie>[]).toList();
      if(selected.value==null||!picks.any((m)=>m.id==selected.value!.id)){
        selected.value=featuredToday(picks).firstOrNull??picks.firstOrNull;featuredId=selected.value?.id;
      }
      if(focused!=null)WidgetsBinding.instance.addPostFrameCallback((_){
        if(!current()||searching)return;
        final row=rowKeys[collections[focused]]?.currentState;
        if(row!=null)row.focusRemembered();else if(contentRegionFocus.context!=null)contentRegionFocus.requestFocus();else focusHero();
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
    final requested=Map<String,String>.of(collections);
    setState(()=>shelves.removeWhere((key,_)=>!requested.containsKey(key)));
    final keys=requested.keys.where((key)=>!key.startsWith('region_')&&(!useHome||!serverKeys.contains(key))).toList();
    // Paint all available cached shelves before waiting on network requests.
    final saved=<String,CatalogSnapshot>{};
    for(var i=0;i<keys.length;i+=4){
      if(!current())return;
      await Future.wait(keys.skip(i).take(4).map((key)async{
        try{
          final cached=await shelfSnapshot(key,mode:'cached',country:country);
          if(!current())return;
          saved[key]=cached;
          if(cached.movies.isNotEmpty)apply(key,cached);
        }catch(_){}
      }));
    }
    // Keep native network fan-out bounded; generation checks reject stale results.
    for(var i=0;i<keys.length;i+=2){
      if(!current())return;
      await Future.wait(keys.skip(i).take(2).map((key)async{
        if(!current()||(!force&&saved[key]?.cacheHit==true&&saved[key]?.stale==false))return;
        try{
          final live=await shelfSnapshot(key,mode:force?'refresh':'normal',country:country);
          if(current())apply(key,live);
        }catch(_){
          if(current()&&shelves[key]?.isNotEmpty!=true)setState(()=>failures[key]='Could not load this collection');
        }
      }));
    }
    if(current()){
      setState(()=>loading=false);
      if(!filtered&&!heroFocus.hasFocus&&!rowKeys.values.any((k)=>k.currentState?.hasActiveFocus==true)){
        final picks=featuredToday(collections.keys.expand((key)=>shelves[key]??<Movie>[]));
        if(picks.isNotEmpty&&(featuredId==null||selected.value==null||!collections.keys.any((key)=>shelves[key]?.any((m)=>m.id==selected.value!.id)==true))){featuredId=picks.first.id;selected.value=picks.first;}
      }
    }
  }
  List<Movie> uniqueMovies(Iterable<Movie> movies,{int limit=100}){
    final seen=<String>{};
    return movies.where((m)=>seen.add(m.id)).take(limit).toList();
  }
  List<Movie> get popularMovies=>uniqueMovies(collections.keys.expand((key)=>shelves[key]??<Movie>[]),limit:30);
  List<Movie> localMatches(String text){
    final needle=text.trim().toLowerCase();
    if(needle.isEmpty)return [];
    final movies=uniqueMovies([
      ...widget.history.movies(),...shelves.values.expand((row)=>row),
    ],limit:1000).where((m)=>m.title.toLowerCase().contains(needle)).toList();
    // Exact and prefix matches lead, preserving catalog order within each group.
    int rank(Movie m)=>m.title.toLowerCase()==needle?0:m.title.toLowerCase().startsWith(needle)?1:2;
    return [for(int r=0;r<3;r++)...movies.where((m)=>rank(m)==r)].take(50).toList();
  }
  void query(String text){
    debounce?.cancel();final n=++generation;
    final needle=text.trim();
    setState((){searchBusy=needle.isNotEmpty;searchError=null;results=localMatches(needle);});
    if(needle.isEmpty)return;
    debounce=Timer(const Duration(milliseconds:350),()async{
      try{
        bool succeeded=false;
        await Future.wait(['trending','series'].map((collection)async{
          try{
            final items=await engine.catalog(collection,query:needle);
            succeeded=true;
            if(mounted&&n==generation)setState(()=>results=uniqueMovies([...results,...localMatches(needle),...items]));
          }catch(_){}
        }));
        if(!succeeded)throw StateError('Search unavailable');
      }catch(_){if(mounted&&n==generation){
        final saved=uniqueMovies([...results,...localMatches(needle)]);
        setState((){results=saved;searchError=saved.isEmpty?'Search unavailable. Try again.':'Showing saved catalog results';});
      }}
      finally{if(mounted&&n==generation)setState(()=>searchBusy=false);}
    });
  }
  void showSection(String name,{bool focusNav=true}){
    if(!searching&&section==name&&!filtered){scrollTop();return;}
    catalogGeneration++;
    if(homeScroll.hasClients)homeScroll.jumpTo(0);
    setState((){
      section=name;searching=false;platform=PlatformBrand.all;
      failures.clear();rowKeys.clear();featuredId=null;loading=true;
      shelves.removeWhere((key,_)=>!collections.containsKey(key));
    });
    selected.value=collections.keys.expand((k)=>shelves[k]??<Movie>[]).firstOrNull;
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&!searching&&section==name&&ModalRoute.of(context)?.isCurrent==true){
        if(homeScroll.hasClients)homeScroll.jumpTo(0);
        if(focusNav)sectionNav.requestFocus();
      }
    });
    load();
  }
  void showSearch(){
    setState(()=>searching=true);
    if(engine.tv)WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&searching)searchPageKey.currentState?.focusKeyboard();
    });
  }
  Future<void> showMyList() async{
    if(openingList||ModalRoute.of(context)?.isCurrent!=true)return;
    openingList=true;
    try{
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MyList(
        store:widget.history.bookmarks,engine:engine,tv:true,onOpen:(ctx,m)=>open(m,routeContext:ctx))));
    }finally{
      openingList=false;
      if(mounted)myListNav.requestFocus();
    }
  }
  Future<void> open(Movie m,{BuildContext? routeContext}) async {
    final target=routeContext??context;
    if(openingTitle||ModalRoute.of(target)?.isCurrent!=true)return;
    openingTitle=true;
    try{
      if(m.id.startsWith('tmdb:')&&!m.isEpisode&&
          (filtered&&engine.platformMetadata?.configured==true||serverKeys.any((key)=>shelves[key]?.any((item)=>item.id==m.id)==true))){
        m=await homeMetadata.resolveTitle(m);
      }else if(m.id.startsWith('tmdb:movie:')&&!m.isEpisode){m=await engine.identifyMovie(m);}
      if(!mounted||!target.mounted||ModalRoute.of(target)?.isCurrent!=true)return;
      final episode=EpisodeIdentity.parse(m);
      final title=episode?.parent(m)??m;
      await pushTitleRoute(target,title.episodic?
        SeriesPage(show:title,engine:engine,history:widget.history,initialEpisode:episode):
        Details(movie:title,engine:engine,history:widget.history),
        resumePlayer:episode==null?null:CinemaPlayer(movie:m,engine:engine,history:widget.history));
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Movie details unavailable. Check your metadata connection.')));
    }finally{
      openingTitle=false;
      if(mounted)setState((){});
    }
  }
  bool backToHome(){
    if(searching||!mainHome){showSection('Home');return true;}
    return false;
  }
  Future<void> manual() async {
    final controller=TextEditingController();
    final value=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Open a permitted media source'),
      content:TextField(controller:controller,autofocus:true,decoration:const InputDecoration(hintText:'magnet:?xt=urn:btih:...')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,controller.text.trim()),child:const Text('Open'))]));
    controller.dispose();
    if(!mounted||value==null||value.isEmpty)return;
    if(!RegExp(r'^magnet:\?xt=urn:btih:[a-fA-F0-9]{40}(?:&.*)?$').hasMatch(value)){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Enter a valid hexadecimal BTIH magnet.')));return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>CinemaPlayer(movie:const Movie(id:'manual',title:'Media source'),engine:engine,history:widget.history,magnet:value)));
    if(mounted)setState((){});
  }
  @override void dispose(){debounce?.cancel();search.dispose();homeScroll.dispose();selected.dispose();homeNav.dispose();movieNav.dispose();seriesNav.dispose();animeNav.dispose();pinoyNav.dispose();myListNav.dispose();searchNav.dispose();menuNav.dispose();heroFocus.dispose();reportFocus.dispose();hideNoticeFocus.dispose();platformStatusFocus.dispose();contentRegionFocus.dispose();homeMetadata.close();super.dispose();}
  @override Widget build(BuildContext context){
    final tv=engine.tv;
    final nav=Focus(canRequestFocus:false,onKeyEvent:navKeys,child:Container(
      decoration:tv?const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0xF0000000),Color(0xB0000000),Colors.transparent])):null,
      padding:EdgeInsets.symmetric(horizontal:tv?40:16,vertical:10),
      child:Row(children:[
        if(tv)Row(mainAxisSize:MainAxisSize.min,children:[const Wordmark(),const SizedBox(width:6),VersionPill(version:engine.appVersion)]),
        Expanded(child:Center(child:SingleChildScrollView(scrollDirection:Axis.horizontal,
          child:Row(mainAxisSize:MainAxisSize.min,children:[
            navButton('Home',homeNav,!searching&&section=='Home',()=>showSection('Home'),category:'Home'),
            navButton('Search',searchNav,searching,showSearch,icon:Icons.search_rounded),
            navButton('My List',myListNav,false,showMyList,icon:Icons.bookmark_border),
            navDivider(),
            navButton('Movies',movieNav,!searching&&section=='Movies',()=>showSection('Movies'),category:'Movies'),
            navButton('TV Series',seriesNav,!searching&&section=='Series',()=>showSection('Series'),category:'Series'),
            navButton('Anime',animeNav,!searching&&section=='Anime',()=>showSection('Anime'),category:'Anime'),
            navDivider(),
            navButton('Pinoy',pinoyNav,!searching&&section=='Pinoy',()=>showSection('Pinoy'),category:'Pinoy'),
          ])))),
        const PresenceIndicator(color:CinemaColors.muted),
        SizedBox(width:tv?100:40,child:Align(alignment:Alignment.centerRight,child:IconButton(key:menuAnchor,focusNode:menuNav,tooltip:'Menu',onPressed:openNavMenu,icon:const Icon(Icons.more_vert))))
      ])));
    return HomeBackGuard(locationKey:'$section:$searching:${platform.key}',navigateHome:backToHome,
      child:Scaffold(body:SafeArea(child:Shortcuts(shortcuts:const {
      SingleActivator(LogicalKeyboardKey.select):ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.enter):ActivateIntent(),
    },child:Stack(children:[
      if(tv&&!searching)Positioned.fill(child:ambient()),
      Positioned.fill(child:Column(children:[
        nav,
        Focus(canRequestFocus:false,onKeyEvent:(node,event){
          if(!tv||event is! KeyDownEvent&&event is! KeyRepeatEvent)return KeyEventResult.ignored;
          if(event.logicalKey==LogicalKeyboardKey.arrowUp){menuNav.requestFocus();return KeyEventResult.handled;}
          if(event.logicalKey==LogicalKeyboardKey.arrowLeft){reportFocus.requestFocus();return KeyEventResult.handled;}
          if(event.logicalKey==LogicalKeyboardKey.arrowRight){hideNoticeFocus.requestFocus();return KeyEventResult.handled;}
          if(event.logicalKey==LogicalKeyboardKey.arrowDown){if(searching){searchPageKey.currentState?.focusKeyboard();}else{focusHero();}return KeyEventResult.handled;}
          return KeyEventResult.ignored;
        },child:SystemNotice(tv:tv,prefs:widget.history.prefs,reportFocus:reportFocus,hideFocus:hideNoticeFocus,
          onHidden:(){if(searching){searchPageKey.currentState?.focusKeyboard();}else{focusHero();}},
          onReport:()=>showReportProblem(context,engine,seller:true))),
        Expanded(child:searching?buildSearch(tv):KeyedSubtree(key:ValueKey('catalog:$section:${platform.key}'),child:buildHome(tv)))
      ]))
    ])))));
  }
  Future<void> openNavMenu() async {
    final anchor=menuAnchor.currentContext?.findRenderObject();
    final overlay=Navigator.of(context).overlay?.context.findRenderObject();
    if(anchor is! RenderBox||overlay is! RenderBox)return;
    final origin=anchor.localToGlobal(Offset.zero,ancestor:overlay);
    final rect=origin & anchor.size;
    final country=engine.providerCountry;
    final catalogRegion=CatalogRegion.current(widget.history.prefs);
    await openSupportMenu(context,engine,()=>showMenu<SupportAction>(context:context,
      position:RelativeRect.fromRect(rect,Offset.zero & overlay.size),
      constraints:const BoxConstraints(minWidth:270,maxWidth:340),
      items:supportMenuItems(engine,includeSettings:true)),history:widget.history);
    if(mounted){setState((){if(country!=engine.providerCountry){platformDirectory=[];if(filtered){shelves.clear();loading=true;catalogGeneration++;selected.value=null;}}});menuNav.requestFocus();if(country!=engine.providerCountry)unawaited(loadPlatforms(force:true));if(catalogRegion!=CatalogRegion.current(widget.history.prefs))changeRegion();}
  }
  Widget navDivider()=>Padding(
    padding:EdgeInsets.symmetric(horizontal:engine.tv?9:5),
    child:ExcludeSemantics(child:Container(width:1,height:19,color:const Color(0x26F5F1EB))));
  Widget navButton(String label,FocusNode node,bool active,VoidCallback action,{IconData? icon,String? category})=>Builder(builder:(ctx)=>Semantics(
    label:icon!=null?label:null,selected:active,
    child:MouseRegion(
      // Mouse hover on a TV browser/emulator behaves like remote focus.
      // Search and the menu deliberately remain explicit actions.
      onEnter:engine.tv&&category!=null?(_){
        if(ModalRoute.of(ctx)?.isCurrent==true)node.requestFocus();
      }:null,
      child:TextButton(
        key:ValueKey('nav-$label'),focusNode:node,autofocus:label=='Home',onFocusChange:(focused){
          if(!focused)return;
          if(!searching)scrollTop();
          WidgetsBinding.instance.addPostFrameCallback((_){
            if(!ctx.mounted||!node.hasFocus||ModalRoute.of(ctx)?.isCurrent!=true)return;
            Scrollable.ensureVisible(ctx,duration:motion,curve:Curves.easeOutCubic);
            // Focus, not Select, changes category. Never steal focus back from
            // a newer remote action or reload a category already on screen.
            if(engine.tv&&category!=null&&(searching||section!=category)){
              showSection(category,focusNav:false);
            }
          });
        },
        onPressed:action,style:TextButton.styleFrom(backgroundColor:active?const Color(0x33444444):Colors.transparent,
          foregroundColor:active?CinemaColors.accent:CinemaColors.ink,
          minimumSize:Size(icon!=null?40:0,40),
          padding:EdgeInsets.symmetric(horizontal:engine.tv?10:8,vertical:10)),
        child:icon==null?Text(label,maxLines:1):Tooltip(message:label,child:Icon(icon,size:22))))));
  Widget buildSearch(bool tv)=>CinemaSearchPage(key:searchPageKey,engine:engine,controller:search,
    movies:search.text.trim().isEmpty?popularMovies:results,busy:searchBusy||(search.text.trim().isEmpty&&loading),
    error:searchError,onQuery:query,onOpen:open,onNav:()=>searchNav.requestFocus());
  Widget poster(Movie m,bool tv)=>RemoteTile(label:m.title,onPressed:()=>open(m),onFocused:()=>selected.value=m,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Expanded(child:Stack(fit:StackFit.expand,children:[CinemaArt(m.poster),Positioned(top:5,left:5,child:PlatformPill(engine:engine,movie:m))])),Padding(padding:const EdgeInsets.all(5),child:Text(m.title,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:tv?15:12)))
  ]));
  Widget shelf(String name,List<Movie> movies,bool tv)=>tv?CinemaShelf(key:rowKeys.putIfAbsent(name,()=>GlobalKey<CinemaShelfState>()),title:name,movies:movies,engine:engine,ranked:isRankedSection(name),history:name=='Continue watching'?widget.history:null,onHighlight:(m)=>selected.value=m,onOpen:open,onVertical:(down)=>moveRow(name,down),onRowFocus:()=>revealRow(name)):Padding(padding:const EdgeInsets.only(bottom:22),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Padding(padding:EdgeInsets.symmetric(horizontal:tv?40:16),child:Text(name,style:TextStyle(fontSize:tv?22:19,fontWeight:FontWeight.w700))),
    const SizedBox(height:10),
    SizedBox(height:tv?204:175,child:ListView.builder(scrollDirection:Axis.horizontal,padding:EdgeInsets.symmetric(horizontal:tv?40:16),itemCount:movies.length,itemBuilder:(_,i)=>Padding(padding:const EdgeInsets.only(right:10),child:SizedBox(width:tv?132:112,child:poster(movies[i],tv)))))
  ]));
  Widget ambient()=>ValueListenableBuilder<Movie?>(valueListenable:selected,builder:(_,m,__)=>m==null?const SizedBox():Stack(fit:StackFit.expand,children:[
      Align(alignment:Alignment.topRight,child:SizedBox(width:MediaQuery.sizeOf(context).width*.88,height:MediaQuery.sizeOf(context).height*.86,child:AnimatedSwitcher(duration:motion,layoutBuilder:(current,previous)=>Stack(fit:StackFit.expand,children:[...previous,if(current!=null)current]),child:CinemaArt(m.art,key:ValueKey(m.art),cacheWidth:1280)))),
      const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(colors:[CinemaColors.canvas,Color(0xB011110F),Color(0x5511110F)],stops:[0,.42,1]))),
      const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.transparent,CinemaColors.canvas],stops:[.25,.96])))
    ]));
  Widget platformRow(bool tv)=>PlatformRail(key:platformRailKey,providers:[...platformDirectory,...platformArtwork],selected:platform,tv:tv,onSelected:selectPlatform,onUp:(){
    if(mainHome&&visibleRows.isNotEmpty){rowKeys[visibleRows.last]?.currentState?.focusRemembered();}
    else if(heroFocus.context!=null){focusHero();}else{sectionNav.requestFocus();}
  },onDown:(){if(filtered)focusFirstShelf();});
  Widget buildHome(bool tv)=>SingleChildScrollView(key:const ValueKey('tv-home-scroll'),controller:homeScroll,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      ValueListenableBuilder<Movie?>(valueListenable:selected,builder:(_,m,__)=>m==null&&loading&&mainHome?CatalogHeroSkeleton(height:tv?246:176,gutter:tv?40:16):m==null?ConstrainedBox(constraints:BoxConstraints(minHeight:tv?270:200),child:Padding(padding:EdgeInsets.fromLTRB(tv?40:16,28,16,16),child:Align(alignment:Alignment.bottomLeft,child:Text(filtered?platform.name:categoryName(section),key:const ValueKey('tv-catalog-heading'),style:const TextStyle(fontSize:32,fontWeight:FontWeight.w800))))):hero(m,tv)),
      if(loading&&!mainHome)const LinearProgressIndicator(minHeight:2),
      if(filtered)platformRow(tv),
      if(continued.isNotEmpty)shelf('Continue watching',continued,tv),
      if(mainHome)Padding(padding:EdgeInsets.symmetric(horizontal:tv?40:16),child:HomeRegionSelector(prefs:widget.history.prefs,onChanged:changeRegion,focusNode:contentRegionFocus,loading:regionLoading)),
      if(filtered&&!loading&&(collections.isEmpty||!collections.keys.any((k)=>shelves[k]?.isNotEmpty==true)))Padding(
        padding:EdgeInsets.symmetric(horizontal:tv?40:16,vertical:16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(platformBusy?'Loading platforms…':'No catalog available for ${platform.name} right now.',style:const TextStyle(color:CinemaColors.muted)),
          if(!platformBusy)Focus(canRequestFocus:false,onKeyEvent:(_,event){
            if(tv&&event is KeyDownEvent&&event.logicalKey==LogicalKeyboardKey.arrowUp){platformRailKey.currentState?.focusRemembered();return KeyEventResult.handled;}
            return KeyEventResult.ignored;
          },child:TextButton(focusNode:platformStatusFocus,onPressed:()=>loadPlatforms(force:true),child:const Text('Refresh platforms'))),
        ])),
      for(final entry in collections.entries)
        if(shelves[entry.key]?.isNotEmpty==true)shelf(entry.value,shelves[entry.key]!,tv)
        else if(loading&&(!entry.key.startsWith('region_')||regionLoading))CatalogShelfSkeleton(title:loadingShelfTitle(entry.key,entry.value),ranked:weeklySectionKeys.contains(entry.key),tv:tv)
        else if((mainHome||filtered)&&failures.containsKey(entry.key))Padding(padding:const EdgeInsets.all(16),child:TextButton(onPressed:()=>load(force:true),child:Text('Retry ${entry.value}'))),
      if(mainHome)platformRow(tv),
      if(!filtered&&!mainHome&&!loading&&(failures.isNotEmpty||!collections.keys.any((k)=>shelves[k]?.isNotEmpty==true)))
        Padding(padding:const EdgeInsets.fromLTRB(40,8,40,28),child:Align(alignment:Alignment.centerLeft,
          child:Focus(canRequestFocus:false,onKeyEvent:(_,event){
            if(event is KeyDownEvent&&event.logicalKey==LogicalKeyboardKey.arrowUp){
              if(visibleRows.isNotEmpty){rowKeys[visibleRows.last]?.currentState?.focusRemembered();}
              else{sectionNav.requestFocus();scrollTop();}
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },child:TextButton(focusNode:platformStatusFocus,
            onPressed:()=>load(force:true),
            child:const Text('Retry catalog'))))),
    ]));
  Widget hero(Movie m,bool tv)=>Stack(children:[
    if(!tv) Positioned.fill(child:Stack(fit:StackFit.expand,children:[
      CinemaArt(m.art,cacheWidth:900),
      const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.transparent,CinemaColors.canvas])))
    ])),
    ConstrainedBox(constraints:BoxConstraints(minHeight:tv?270:340),child:SizedBox(width:double.infinity,
      child:Padding(padding:EdgeInsets.fromLTRB(tv?40:16,24,16,16),child:Align(alignment:Alignment.bottomLeft,heightFactor:1,
        child:ConstrainedBox(constraints:BoxConstraints(maxWidth:tv?440:340),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(!filtered)Padding(padding:const EdgeInsets.only(bottom:8),child:Text(
            m.id==featuredId?categoryFeature(section):categoryName(section).toUpperCase(),
            key:const ValueKey('tv-catalog-heading'),style:const TextStyle(color:CinemaColors.accent,fontSize:12,fontWeight:FontWeight.w700,letterSpacing:1.6))),
          Text(m.title,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:tv?42:32,height:1.05,fontWeight:FontWeight.w800)),
          if(m.metadata.isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text(m.metadata,style:const TextStyle(color:CinemaColors.muted))),
          if(tv)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(m.description,maxLines:2,overflow:TextOverflow.ellipsis)),
          const SizedBox(height:14),Focus(canRequestFocus:false,onKeyEvent:heroKeys,child:FilledButton.icon(focusNode:heroFocus,onFocusChange:(focused){if(focused&&tv)scrollTop();},onPressed:()=>open(m),icon:const Icon(Icons.play_arrow),label:Text(m.isEpisode?'Resume':m.episodic?'Episodes':'Watch')))
        ]))))))
  ]);
}
class Details extends StatelessWidget {
  final Movie movie;final NativeEngine engine;final History history;
  const Details({super.key,required this.movie,required this.engine,required this.history});
  @override Widget build(BuildContext context)=>BackNavigationScope(child:Scaffold(body:SafeArea(child:Stack(fit:StackFit.expand,children:[
    CinemaArt(movie.art,cacheWidth:1280),
    const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Color(0x6611110F),CinemaColors.canvas],stops:[0,.86]))),
    Padding(padding:EdgeInsets.all(engine.tv?40:20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      IconButton(onPressed:()=>Navigator.maybePop(context),icon:const Icon(Icons.arrow_back)),
      Expanded(child:Align(alignment:Alignment.bottomLeft,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:650),child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(movie.title,style:TextStyle(fontWeight:FontWeight.w800,fontSize:engine.tv?44:34)),const SizedBox(height:8),Text(movie.year),
        SourceAvailabilityIndicator(mediaKey:movie.id,lookup:()=>engine.checkSourceAvailability(movie),comingSoon:movie.comingSoonAt(DateTime.now()),allowRetry:!engine.tv),
        const SizedBox(height:12),Text(movie.description,style:const TextStyle(fontSize:16)),const SizedBox(height:22),
        Wrap(spacing:12,runSpacing:8,children:[
          FilledButton.icon(autofocus:true,onPressed:(){
            if(ModalRoute.of(context)?.isCurrent==true)Navigator.push(context,MaterialPageRoute(builder:(_)=>CinemaPlayer(movie:movie,engine:engine,history:history)));
          },icon:const Icon(Icons.play_arrow),label:Text(history.position(movie)>Duration.zero?'Resume':'Play')),
          BookmarkButton(movie:movie,store:history.bookmarks,tv:engine.tv),
        ])
      ])))))
    ]))
  ]))));
}

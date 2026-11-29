import 'dart:async';
import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ismegg/engine.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog.dart';
import 'local_player.dart';
import 'cinema_scene.dart';
import 'title_page.dart';
import 'native_engine.dart';
import 'stream_player.dart';
import 'desktop_style.dart';
import 'desktop_poster.dart';
import 'search_filters.dart';
import 'setup_page.dart';
import 'brand_mark.dart';

export 'desktop_poster.dart' show DesktopPoster;

Future<void> main()async{
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final prefs=await SharedPreferences.getInstance();
  runApp(DesktopApp(prefs:prefs,catalog:CinemetaDesktopCatalog()));
}
class DesktopApp extends StatelessWidget{
  final SharedPreferences prefs;
  final DesktopCatalog catalog;
  const DesktopApp({super.key,required this.prefs,required this.catalog});
  @override Widget build(BuildContext context)=>MaterialApp(
    title:'isme.gg Desktop',debugShowCheckedModeBanner:false,
    theme:DesktopStyle.theme(),home:DesktopHome(prefs:prefs,catalog:catalog));
}

class DesktopHome extends StatefulWidget{
  final SharedPreferences prefs;
  final DesktopCatalog catalog;
  const DesktopHome({super.key,required this.prefs,required this.catalog});
  @override State<DesktopHome> createState()=>_DesktopHomeState();
}
class _DesktopHomeState extends State<DesktopHome>{
  static const storageKey='desktop.saved.v1';
  final search=TextEditingController(),searchFocus=FocusNode();
  final scroll=ScrollController();
  final saved=<String,Movie>{},watched=<String,Movie>{};
  DesktopPage page=DesktopPage.home;
  List<Movie> items=[],pinoy=[],korean=[],homeMovies=[],homeSeries=[];
  bool loading=true,moviesLoading=true,seriesLoading=true;
  String? error,moviesError,seriesError;
  bool picking=false,saving=false,settings=false;
  String settingsSection='Interface';
  late bool sidebarCollapsed=widget.prefs.getBool('desktop.sidebarCollapsed')??false;
  void toggleSidebar(){
    DesktopPoster.dismissPreview();
    setState(()=>sidebarCollapsed=!sidebarCollapsed);
    unawaited(widget.prefs.setBool('desktop.sidebarCollapsed',sidebarCollapsed));
  }
  late bool setupDone=widget.prefs.getBool(desktopSetupKey)??false;
  late bool reduceMotion=widget.prefs.getBool(desktopMotionKey)??false;
  Movie? selected;
  BrowseFilters filters=const BrowseFilters();
  int featuredIndex=0,generation=0,homeGeneration=0;
  double previousScroll=0;
  Timer? debounce;
  static const labels=['Home','Movies','Series','Search','My List'];
  static const icons=[Icons.home_outlined,Icons.movie_outlined,Icons.tv_outlined,
    Icons.search,Icons.bookmark_outline];

  @override void initState(){
    super.initState();
    for(final row in widget.prefs.getStringList(storageKey)??[]){
      try{final m=Movie.fromJson(jsonDecode(row) as Map<String,dynamic>);
        if(m.id.isNotEmpty&&m.title.isNotEmpty)saved[m.id]=m;}catch(_){}
    }
    readWatched();unawaited(loadRegional());unawaited(loadHome());
  }
  Future<void> loadRegional()async{
    Future<List<Movie>> read(String name)async{
      try{
        final json=jsonDecode(await rootBundle.loadString('assets/catalogs/$name.json')) as Map<String,dynamic>;
        return CatalogSnapshot.fromJson(json).movies;
      }catch(_){return [];}
    }
    final lists=await Future.wait([read('pinoy'),read('korean')]);
    if(mounted)setState((){pinoy=lists[0];korean=lists[1];});
  }
  void readWatched(){
    watched.clear();
    for(final row in widget.prefs.getStringList('desktop.watched.v1')??[]){
      try{final m=Movie.fromJson(jsonDecode(row) as Map<String,dynamic>);
        if(m.id.isNotEmpty&&m.title.isNotEmpty)watched[m.id]=m;}catch(_){}
    }
  }
  @override void dispose(){
    DesktopPoster.dismissPreview();debounce?.cancel();
    search.dispose();searchFocus.dispose();scroll.dispose();widget.catalog.close();super.dispose();
  }
  Future<void> loadHome()async{
    final request=++homeGeneration;
    setState((){moviesLoading=true;seriesLoading=true;moviesError=null;seriesError=null;});
    Future<void> shelf(DesktopPage type)async{
      try{
        final rows=await widget.catalog.browse(type);
        if(!mounted||request!=homeGeneration)return;
        setState((){if(type==DesktopPage.movies){homeMovies=rows;moviesLoading=false;}
          else{homeSeries=rows;seriesLoading=false;}});
      }catch(_){
        if(!mounted||request!=homeGeneration)return;
        setState((){if(type==DesktopPage.movies){moviesError='Movies unavailable';moviesLoading=false;}
          else{seriesError='Series unavailable';seriesLoading=false;}});
      }
    }
    await Future.wait([shelf(DesktopPage.movies),shelf(DesktopPage.series)]);
  }
  Future<void> load()async{
    final request=++generation;
    final current=page;
    if(current==DesktopPage.home){await loadHome();return;}
    if(current==DesktopPage.saved){
      setState((){loading=false;error=null;items=saved.values.toList();});return;
    }
    final q=current==DesktopPage.search?search.text.trim():'';
    setState((){loading=true;error=null;});
    try{
      final result=await widget.catalog.browse(current,query:q);
      if(mounted&&request==generation&&page==current)setState((){items=result;loading=false;});
    }catch(_){
      if(mounted&&request==generation&&page==current)setState((){error='Could not refresh titles. Check your connection.';loading=false;});
    }
  }
  void navigate(DesktopPage next,{BrowseFilters? preset,bool focusSearch=false}){
    DesktopPoster.dismissPreview();debounce?.cancel();++generation;
    if(scroll.hasClients)scroll.jumpTo(0);
    setState((){
      if(page!=next){items=[];error=null;loading=true;}
      page=next;selected=null;settings=false;featuredIndex=0;
      if(preset!=null){filters=preset;search.clear();}
    });
    if(next==DesktopPage.home){
      if(homeMovies.isEmpty&&homeSeries.isEmpty&&!moviesLoading&&!seriesLoading)unawaited(loadHome());
    }else{unawaited(load());}
    if(next==DesktopPage.search&&focusSearch){
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted&&page==next&&selected==null)searchFocus.requestFocus();});
    }else{searchFocus.unfocus();}
  }
  void searchChanged(String value){
    debounce?.cancel();++generation;
    setState((){loading=true;error=null;});
    debounce=Timer(const Duration(milliseconds:350),()=>unawaited(load()));
  }
  Future<bool> toggleSaved(Movie movie)async{
    if(saving)return saved.containsKey(movie.id);
    saving=true;final wasSaved=saved.containsKey(movie.id);
    final updated=Map<String,Movie>.of(saved);
    if(wasSaved){updated.remove(movie.id);}else{updated[movie.id]=movie;}
    try{
      if(!await widget.prefs.setStringList(storageKey,updated.values.map((m)=>jsonEncode(m.toJson())).toList()))throw StateError('Save failed');
      if(mounted)setState((){saved..clear()..addAll(updated);
        if(page==DesktopPage.saved)items=saved.values.toList();});
      return !wasSaved;
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save your list.')));
      return wasSaved;
    }finally{saving=false;}
  }
  Future<void> openVideo()async{
    if(picking)return;
    picking=true;DesktopPoster.dismissPreview();
    try{
      final file=await openFile(acceptedTypeGroups:const [
        XTypeGroup(label:'Video files',extensions:['mp4','mkv','webm','mov','avi','m4v','ts']),
      ]);
      if(file==null||!mounted)return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DesktopLocalPlayer(path:file.path)));
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open a video file.')));}
    finally{picking=false;}
  }
  Future<void> play(Movie movie,{String episode=''})async{
    DesktopPoster.dismissPreview();
    if(!DesktopNativeEngine.available){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Prepare the native desktop engine to watch online.')));return;
    }
    final catalog=widget.catalog;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>
      DesktopStreamPlayer(movie:movie,prefs:widget.prefs,episode:episode,
        loadEpisodes:movie.episodic&&catalog is CinemetaDesktopCatalog?()=>catalog.episodes(movie):null)));
    if(mounted)setState(readWatched);
  }
  void details(Movie m){
    DesktopPoster.dismissPreview();searchFocus.unfocus();
    if(selected==null&&scroll.hasClients)previousScroll=scroll.offset;
    setState((){selected=m;settings=false;});
  }
  void back(){
    if(DesktopPoster.hasPreview){DesktopPoster.dismissPreview();return;}
    if(selected!=null||settings){
      setState((){selected=null;settings=false;});
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(mounted&&scroll.hasClients)scroll.jumpTo(previousScroll.clamp(0.0,scroll.position.maxScrollExtent).toDouble());
      });
    }else if(page!=DesktopPage.home){navigate(DesktopPage.home);}
  }
  void openSettings(){
    DesktopPoster.dismissPreview();
    if(selected==null&&scroll.hasClients)previousScroll=scroll.offset;
    setState((){settings=true;selected=null;});
  }
  void motion(bool value){
    setState(()=>reduceMotion=value);
    unawaited(widget.prefs.setBool(desktopMotionKey,value));
  }
  Future<void> finishSetup()async{
    if(!await widget.prefs.setBool(desktopSetupKey,true))throw StateError('Save failed');
    if(mounted)setState(()=>setupDone=true);
  }
  List<Movie> unique(Iterable<Movie> rows){
    final seen=<String>{};return rows.where((m)=>seen.add(m.id)).toList();
  }
  List<Movie> get catalogRows=>unique([...homeMovies,...homeSeries,...items,...pinoy,...korean]);
  Widget poster(Movie m)=>DesktopPoster(key:ValueKey(m.id),movie:m,saved:saved.containsKey(m.id),
    onOpen:()=>details(m),onSave:()=>unawaited(toggleSaved(m)));
  List<Movie> related(Movie m){
    final genres=m.genre.split(',').map((s)=>s.trim().toLowerCase()).where((s)=>s.isNotEmpty).toSet();
    return catalogRows.where((other)=>other.id!=m.id&&other.episodic==m.episodic&&
      other.genre.split(',').any((g)=>genres.contains(g.trim().toLowerCase()))).toList();
  }
  Widget shelfSkeleton(String title)=>Padding(padding:const EdgeInsets.fromLTRB(28,12,0,28),child:Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:22)),const SizedBox(height:12),
      SizedBox(height:DesktopStyle.shelfHeight,child:ListView.separated(physics:const NeverScrollableScrollPhysics(),
        scrollDirection:Axis.horizontal,itemCount:14,separatorBuilder:(_,__)=>const SizedBox(width:DesktopStyle.posterGap),
        itemBuilder:(_,__)=>const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          DesktopSkeleton(width:DesktopStyle.posterWidth,height:DesktopStyle.posterHeight),SizedBox(height:8),DesktopSkeleton(width:110,height:12),
        ]))),
    ]));
  Widget shelfError(String message)=>Padding(padding:const EdgeInsets.fromLTRB(28,14,28,14),
    child:Row(children:[Expanded(child:Text(message,style:const TextStyle(color:DesktopStyle.muted))),
      TextButton(onPressed:()=>unawaited(loadHome()),child:const Text('Retry'))]));
  Widget cinematicHome(){
    final all=unique([...homeMovies,...homeSeries]);
    final candidates=all.where((m)=>m.backdrop.isNotEmpty).take(8).toList();
    final features=candidates.isEmpty?all.take(8).toList():candidates;
    final featured=features.isEmpty?null:features[featuredIndex%features.length];
    Widget selector()=>Row(mainAxisSize:MainAxisSize.min,children:[
      IconButton(tooltip:'Previous feature',iconSize:18,
        onPressed:()=>setState(()=>featuredIndex=(featuredIndex+features.length-1)%features.length),icon:const Icon(Icons.chevron_left)),
      for(var i=0;i<features.length;i++)Tooltip(message:'Feature ${i+1}',child:InkWell(
        onTap:()=>setState(()=>featuredIndex=i),child:Padding(padding:const EdgeInsets.symmetric(vertical:14,horizontal:3),
          child:Container(width:i==featuredIndex%features.length?24:12,height:3,
            decoration:BoxDecoration(color:i==featuredIndex%features.length?DesktopStyle.accent:DesktopStyle.line,
              borderRadius:BorderRadius.circular(3)))))),
      IconButton(tooltip:'Next feature',iconSize:18,
        onPressed:()=>setState(()=>featuredIndex=(featuredIndex+1)%features.length),icon:const Icon(Icons.chevron_right)),
    ]);
    return LayoutBuilder(builder:(context,box){
      final heroHeight=(box.maxHeight*.70).clamp(box.maxWidth<680?440.0:510.0,840.0).toDouble();
      final catalog=widget.catalog;
      return CustomScrollView(key:const PageStorageKey('home'),controller:scroll,slivers:[
        SliverToBoxAdapter(child:featured!=null?CinemaScene(movie:featured,height:heroHeight,
          titleLogo:catalog is CinemetaDesktopCatalog?catalog.logoFor(featured):'',
          saved:saved.containsKey(featured.id),onSave:()=>unawaited(toggleSaved(featured)),
          onDetails:()=>details(featured),onPlay:DesktopNativeEngine.available&&!featured.episodic?()=>unawaited(play(featured)):null,
          footer:features.length>1?selector():null):moviesLoading||seriesLoading?
          DesktopSkeleton(height:heroHeight):shelfError('Featured titles could not load.')),
        SliverToBoxAdapter(child:CinemaShelf(title:'Continue watching',movies:watched.values.toList(),poster:(m)=>DesktopPoster(
          movie:m,saved:saved.containsKey(m.id),onSave:()=>unawaited(toggleSaved(m)),onOpen:(){
            final episode=widget.prefs.getString('desktop.lastEpisode.${m.id}')??'';
            if(DesktopNativeEngine.available&&(!m.episodic||episode.isNotEmpty)){unawaited(play(m,episode:episode));}
            else{details(m);}
          }))),
        SliverToBoxAdapter(child:homeMovies.isEmpty&&moviesLoading?shelfSkeleton('Discover movies'):
          moviesError!=null&&homeMovies.isEmpty?shelfError(moviesError!):CinemaShelf(title:'Discover movies',
            movies:homeMovies,poster:poster,onMore:()=>navigate(DesktopPage.search,preset:const BrowseFilters(format:'Movies')))),
        SliverToBoxAdapter(child:homeSeries.isEmpty&&seriesLoading?shelfSkeleton('Series to explore'):
          seriesError!=null&&homeSeries.isEmpty?shelfError(seriesError!):CinemaShelf(title:'Series to explore',
            movies:homeSeries,poster:poster,onMore:()=>navigate(DesktopPage.search,preset:const BrowseFilters(format:'Series')))),
        SliverToBoxAdapter(child:CinemaShelf(title:'Filipino cinema',movies:pinoy,poster:poster,
          onMore:()=>navigate(DesktopPage.search,preset:const BrowseFilters(collection:'Filipino')))),
        SliverToBoxAdapter(child:CinemaShelf(title:'Korean cinema',movies:korean,poster:poster,
          onMore:()=>navigate(DesktopPage.search,preset:const BrowseFilters(collection:'Korean')))),
        SliverToBoxAdapter(child:CinemaShelf(title:'My List',movies:saved.values.toList(),poster:poster,
          onMore:()=>navigate(DesktopPage.saved))),
      ]);
    });
  }
  Widget gridPage(){
    final regional=filters.collection=='Filipino'?pinoy:filters.collection=='Korean'?korean:unique([...pinoy,...korean]);
    final q=search.text.trim().toLowerCase();
    final base=page==DesktopPage.search?unique([
      if(filters.collection=='All')...items,
      ...regional.where((m)=>q.isEmpty||m.title.toLowerCase().contains(q)),
      if(filters.collection!='All')...items,
    ]):items;
    final shown=page==DesktopPage.search?filters.apply(base,
      filipino:pinoy.map((m)=>m.id).toSet(),korean:korean.map((m)=>m.id).toSet()):base;
    return CustomScrollView(controller:scroll,slivers:[
      SliverToBoxAdapter(child:page==DesktopPage.search?DesktopSearchFilters(
        controller:search,focus:searchFocus,onQuery:searchChanged,filters:filters,
        available:base,onChange:(v){DesktopPoster.dismissPreview();setState(()=>filters=v);}):
        Padding(padding:const EdgeInsets.fromLTRB(24,20,24,18),child:Text(labels[page.index],
          style:const TextStyle(fontSize:30,fontWeight:FontWeight.w700)))),
      if(loading)const SliverToBoxAdapter(child:LinearProgressIndicator(minHeight:2)),
      if(error!=null)SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(24),child:Row(children:[
        Expanded(child:Text(error!)),TextButton(onPressed:()=>unawaited(load()),child:const Text('Retry')),
      ]))),
      if(shown.isEmpty&&!loading&&error==null)SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(48),
        child:Center(child:Text(page==DesktopPage.saved?'Your list is empty.':'No titles match your filters.')))),
      if(shown.isNotEmpty||loading)SliverPadding(padding:const EdgeInsets.fromLTRB(24,14,24,24),
        sliver:SliverGrid(delegate:SliverChildBuilderDelegate((context,i)=>shown.isEmpty?
          const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Expanded(child:DesktopSkeleton(width:double.infinity)),SizedBox(height:6),DesktopSkeleton(width:110,height:12),
          ]):poster(shown[i]),childCount:shown.isEmpty?24:shown.length),
          gridDelegate:const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent:238,
            crossAxisSpacing:DesktopStyle.posterGap,mainAxisSpacing:24,childAspectRatio:.54))),
    ]);
  }
  Widget railButton(String label,IconData icon,bool active,VoidCallback action,bool compact){
    final foreground=active?DesktopStyle.accent:DesktopStyle.muted;
    return Padding(padding:EdgeInsets.symmetric(horizontal:compact?8:14,vertical:3),
      child:Tooltip(message:label,child:Semantics(selected:active,button:true,
        child:Material(color:active?DesktopStyle.accent.withValues(alpha:.12):Colors.transparent,
          borderRadius:BorderRadius.circular(10),child:InkWell(onTap:action,
            borderRadius:BorderRadius.circular(10),child:SizedBox(height:48,child:Row(
              mainAxisAlignment:compact?MainAxisAlignment.center:MainAxisAlignment.start,children:[
                if(!compact)const SizedBox(width:14),
                Icon(icon,size:22,color:foreground),
                if(!compact)...[
                  const SizedBox(width:13),
                  Expanded(child:Text(label,style:TextStyle(fontSize:14,fontWeight:active?FontWeight.w600:FontWeight.w500,
                    color:active?DesktopStyle.accent:DesktopStyle.ink))),
                  if(active)Container(width:3,height:22,margin:const EdgeInsets.only(right:8),
                    decoration:BoxDecoration(color:DesktopStyle.accent,borderRadius:BorderRadius.circular(2))),
                ],
              ])))))));
  }
  Widget rail(bool compact,bool narrow)=>SizedBox(
    key:const ValueKey('desktop-sidebar'),
    width:compact?DesktopStyle.railWidth:DesktopStyle.sidebarWidth,
    child:DecoratedBox(decoration:const BoxDecoration(color:DesktopStyle.rail,
      border:Border(right:BorderSide(color:DesktopStyle.line))),child:Column(children:[
      Padding(padding:EdgeInsets.fromLTRB(compact?8:16,20,compact?8:12,18),
        child:Tooltip(message:'isme.gg',child:InkWell(onTap:()=>navigate(DesktopPage.home),
          borderRadius:BorderRadius.circular(8),child:Row(mainAxisAlignment:compact?MainAxisAlignment.center:MainAxisAlignment.start,children:[
            const DesktopBrandMark(size:36),
            if(!compact)...[
              const SizedBox(width:10),
              const Expanded(child:Text('isme.gg',style:TextStyle(fontSize:24,fontWeight:FontWeight.w800,letterSpacing:-.8))),
            ],
          ])))),
      if(!narrow)Align(alignment:compact?Alignment.center:Alignment.centerRight,
        child:Padding(padding:EdgeInsets.only(right:compact?0:14,bottom:8),
          child:IconButton(tooltip:compact?'Expand sidebar':'Collapse sidebar',onPressed:toggleSidebar,
            icon:Icon(compact?Icons.keyboard_double_arrow_right:Icons.keyboard_double_arrow_left,color:DesktopStyle.muted)))),
      Expanded(child:ListView(padding:const EdgeInsets.only(top:6),children:[
        if(!compact)const Padding(padding:EdgeInsets.fromLTRB(28,8,12,8),
          child:Text('DISCOVER',style:TextStyle(fontSize:11,letterSpacing:1.5,fontWeight:FontWeight.w600,color:DesktopStyle.muted))),
        for(final i in [0,3,1,2])railButton(labels[i],icons[i],!settings&&page.index==i,
          ()=>navigate(DesktopPage.values[i],focusSearch:i==3),compact),
        const SizedBox(height:20),
        if(!compact)const Padding(padding:EdgeInsets.fromLTRB(28,8,12,8),
          child:Text('LIBRARY',style:TextStyle(fontSize:11,letterSpacing:1.5,fontWeight:FontWeight.w600,color:DesktopStyle.muted))),
        railButton(labels[4],icons[4],!settings&&page.index==4,()=>navigate(DesktopPage.saved),compact),
      ])),
      railButton('Open file',Icons.folder_open_outlined,false,()=>unawaited(openVideo()),compact),
      railButton('Settings',Icons.settings_outlined,settings,openSettings,compact),
      if(!compact)const Padding(padding:EdgeInsets.fromLTRB(28,12,14,20),
        child:Align(alignment:Alignment.centerLeft,child:Text('DESKTOP',style:TextStyle(fontSize:10,letterSpacing:2,color:DesktopStyle.muted)))),
      if(compact)const SizedBox(height:12),
    ])));
  Widget settingsPage()=>LayoutBuilder(builder:(context,box){
    const sections=['Interface','Playback','App'];
    final compact=box.maxWidth<650;
    final body=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(settingsSection,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w700)),
      const SizedBox(height:16),
      if(settingsSection=='Interface')...[
        SwitchListTile(contentPadding:EdgeInsets.zero,value:reduceMotion,onChanged:motion,title:const Text('Reduce motion'),
          subtitle:const Text('Disable decorative transitions and automatic hover previews.')),
        const SizedBox(height:22),
        const Text('Appearance',style:TextStyle(fontWeight:FontWeight.w600)),
        const SizedBox(height:10),
        Container(width:double.infinity,padding:const EdgeInsets.all(18),
          decoration:BoxDecoration(color:DesktopStyle.panel,border:Border.all(color:DesktopStyle.accent),
            borderRadius:BorderRadius.circular(DesktopStyle.radius)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('isme.gg dark',style:TextStyle(fontSize:16,fontWeight:FontWeight.w700)),
            const SizedBox(height:8),const Text('Artwork-first cinema palette',style:TextStyle(color:DesktopStyle.muted)),
            const SizedBox(height:12),
            Wrap(spacing:8,children:[for(final c in [DesktopStyle.canvas,DesktopStyle.panel,DesktopStyle.ink,DesktopStyle.accent])
              Container(width:36,height:36,decoration:BoxDecoration(color:c,border:Border.all(color:DesktopStyle.line),
                borderRadius:BorderRadius.circular(4)))]),
          ])),
      ]else if(settingsSection=='Playback')...[
        SwitchListTile(contentPadding:EdgeInsets.zero,
          title:const Text('Autoplay next episode'),
          subtitle:const Text('Prepare the next episode and continue when playback finishes.'),
          value:widget.prefs.getBool('desktop.autoplayNext')??true,
          onChanged:(value){unawaited(widget.prefs.setBool('desktop.autoplayNext',value));setState((){});}),
        const Divider(),
        ListTile(contentPadding:EdgeInsets.zero,title:Text(DesktopNativeEngine.available?'Native engine detected':'Native engine not prepared'),
          subtitle:const Text('The native engine runs on this computer. Media is not hosted by isme.gg.'),
          leading:const Icon(Icons.memory)),
        const Divider(),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Open local video'),subtitle:const Text('Choose a file to play'),
          trailing:const Icon(Icons.folder_open),onTap:()=>unawaited(openVideo())),
      ]else...[
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Revisit first-run setup'),trailing:const Icon(Icons.chevron_right),
          onTap:()=>setState(()=>setupDone=false)),
        const Divider(),
        const ListTile(contentPadding:EdgeInsets.zero,title:Text('Keyboard shortcuts'),
          subtitle:Text('Ctrl+K Search / Ctrl+O Open file / Ctrl+R Refresh / Escape Back')),
      ],
    ]);
    Widget category(String section)=>TextButton(
      style:TextButton.styleFrom(alignment:Alignment.centerLeft,
        backgroundColor:section==settingsSection?DesktopStyle.ink:Colors.transparent,
        foregroundColor:section==settingsSection?DesktopStyle.canvas:DesktopStyle.muted,
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(4))),
      onPressed:()=>setState(()=>settingsSection=section),child:Text(section));
    return Padding(padding:const EdgeInsets.fromLTRB(24,20,24,0),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Settings',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
        const SizedBox(height:6),const Text('Make isme.gg yours.',style:TextStyle(color:DesktopStyle.muted)),
        const SizedBox(height:18),
        if(compact)Wrap(spacing:8,children:[for(final s in sections)category(s)]),
        if(compact)const SizedBox(height:14),
        Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(!compact)SizedBox(width:190,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,
            children:[for(final s in sections)category(s)])),
          if(!compact)const SizedBox(width:24),
          Expanded(child:SingleChildScrollView(key:ValueKey(settingsSection),
            child:Align(alignment:Alignment.topLeft,child:ConstrainedBox(
              constraints:const BoxConstraints(maxWidth:960),child:body)))),
        ])),
      ]));
  });
  Widget content(){
    final m=selected;
    if(settings)return settingsPage();
    if(m!=null){
      final matches=related(m);
      final fallback=catalogRows.where((other)=>other.id!=m.id&&other.episodic==m.episodic).toList();
      return DesktopTitlePage(key:ValueKey(m.id),movie:m,prefs:widget.prefs,
        initialSaved:saved.containsKey(m.id),playbackAvailable:DesktopNativeEngine.available,
        catalog:widget.catalog,onSave:()=>toggleSaved(m),onPlay:(episode)=>play(m,episode:episode),
        onBack:back,related:matches.isNotEmpty?matches:fallback,
        relatedHeading:matches.isNotEmpty?'More like this':m.episodic?'Explore more series':'Explore more movies',
        relatedPoster:poster);
    }
    return page==DesktopPage.home?cinematicHome():gridPage();
  }
  @override Widget build(BuildContext context)=>MediaQuery(
    data:MediaQuery.of(context).copyWith(disableAnimations:reduceMotion||MediaQuery.disableAnimationsOf(context)),
    child:Scaffold(body:SafeArea(child:setupDone?CallbackShortcuts(bindings:{
      const SingleActivator(LogicalKeyboardKey.keyK,control:true):()=>navigate(DesktopPage.search,focusSearch:true),
      const SingleActivator(LogicalKeyboardKey.keyO,control:true):()=>unawaited(openVideo()),
      const SingleActivator(LogicalKeyboardKey.keyR,control:true):()=>unawaited(load()),
      const SingleActivator(LogicalKeyboardKey.escape):back,
    },child:Focus(autofocus:true,child:LayoutBuilder(builder:(context,box){
      final narrow=box.maxWidth<640;
      final compact=narrow||sidebarCollapsed;
      return Row(children:[
        rail(compact,narrow),
        Expanded(child:NotificationListener<ScrollNotification>(
          onNotification:(notification){if(notification is ScrollStartNotification)DesktopPoster.dismissPreview();return false;},
          child:content())),
      ]);
    }))):DesktopSetup(artwork:unique([...pinoy,...korean,...homeMovies,...homeSeries]),
      reduceMotion:reduceMotion,onMotion:motion,onFinish:finishSetup))));
}

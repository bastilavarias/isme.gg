import 'dart:async';
import 'dart:convert';
import 'dart:io' show File,exit;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:ismegg/catalog_region.dart';
import 'package:ismegg/home_metadata_adapter.dart';
import 'package:ismegg/catalog_skeleton.dart';
import 'package:ismegg/mobile/mobile_discovery.dart' show regionalDiscoveryNames;
import 'package:ismegg/metadata_home.dart';
import 'package:ismegg/local_profile.dart';
import 'package:ismegg/profile_setup.dart';
import 'package:ismegg/profile_store.dart';
import 'package:ismegg/profile_selector.dart';
import 'package:ismegg/profile_avatar.dart';
import 'package:ismegg/wordmark.dart';
import 'package:ismegg/presence.dart';
import 'package:ismegg/system_notice.dart';
import 'package:ismegg/performance_recovery.dart';
import 'package:ismegg/offline_downloads.dart';
import 'package:ismegg/offline_ui.dart';
import 'offline_transport.dart';
import 'local_player.dart';
import 'package:ismegg/whats_new/releases/v0_3_0.dart';
import 'package:ismegg/whats_new/releases/v0_3_2.dart';
import 'package:ismegg/whats_new/releases/v0_4_2.dart';
import 'package:ismegg/whats_new/releases/v0_4_5.dart';
import 'package:ismegg/whats_new/releases/v0_4_6.dart';
import 'package:ismegg/whats_new/releases/v0_4_7.dart';
import 'package:ismegg/whats_new/releases/v0_4_8.dart';
import 'package:ismegg/whats_new/releases/v0_4_9.dart';
import 'package:ismegg/whats_new/releases/v0_4_10.dart';
import 'package:ismegg/whats_new/releases/v0_5_0.dart';
import 'package:ismegg/whats_new/releases/v0_5_1.dart';
import 'package:ismegg/whats_new/releases/v0_5_2.dart';
import 'package:ismegg/whats_new/releases/v0_5_3.dart';
import 'package:ismegg/whats_new/releases/v0_5_4.dart';
import 'package:ismegg/whats_new/releases/v0_6_0.dart';
import 'package:ismegg/whats_new/releases/v0_6_1.dart';
import 'package:ismegg/whats_new/releases/v0_6_2.dart';
import 'package:ismegg/whats_new/releases/v0_6_3.dart';
import 'package:ismegg/whats_new/releases/v0_6_4.dart';
import 'package:ismegg/whats_new/releases/v0_7_0.dart';
import 'package:ismegg/whats_new/releases/v0_7_1.dart';
import 'package:ismegg/holiday/holiday_screen.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog.dart';
import 'cinema_scene.dart';
import 'title_page.dart';
import 'native_engine.dart';
import 'stream_player.dart';
import 'desktop_style.dart';
import 'desktop_poster.dart';
import 'search_filters.dart';
import 'setup_page.dart';
import 'brand_mark.dart';
import 'metadata.dart';
import 'platforms.dart';
import 'title_history.dart';
import 'library_store.dart';
import 'playback_preferences.dart';
import 'desktop_updates.dart';
import 'desktop_update_dialog.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ismegg/platform_rail.dart' show PlatformBrand;

export 'desktop_poster.dart' show DesktopPoster;

Future<void> main()async{
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final prefs=await SharedPreferences.getInstance();
  try{
    final store=ProfileStore(prefs);
    await store.initialize();
    // Establish and upgrade the physical schema before profile selection.
    // No user profile is opened or created by this schema-only initialization.
    await DesktopLibrary.initialize(prefs);
    runApp(PresenceScope(desktop:true,child:MaterialApp(title:'isme.gg Desktop',debugShowCheckedModeBanner:false,
      theme:DesktopStyle.theme(),home:ProfileSelector(prefs:prefs,tv:false,
        deleteData:(id)async{
          final library=await DesktopLibrary.open(prefs,profileId:id);
          try{await library.clearProfile();}finally{await library.close();}
        },open:(profile)async{
          final library=await DesktopLibrary.open(profile,profileId:profile.profileId);
          return ProfileSession(reset:library.clearProfile,close:library.close,
            child:PerformanceRecoveryGate(profile:profile,clear:profile.clearTemporary,
              child:DesktopHome(prefs:profile,catalog:CinemetaDesktopCatalog(library:library),library:library)));
        }))));
  }catch(_){
    runApp(MaterialApp(theme:DesktopStyle.theme(),home:const Scaffold(body:Center(
      child:Padding(padding:EdgeInsets.all(32),child:Text(
        'Could not open the local library. Close the app and retry. Existing data has not been reset.',
        textAlign:TextAlign.center))))));
  }
}
class DesktopApp extends StatelessWidget{
  final SharedPreferences prefs;
  final DesktopCatalog catalog;
  final DesktopLibrary? library;
  final bool existingInstall,enableProfileSetup;
  const DesktopApp({super.key,required this.prefs,required this.catalog,this.library,this.existingInstall=false,this.enableProfileSetup=false});
  Widget home()=>PerformanceRecoveryGate(
      clear:()=>clearPerformanceCaches(()async{
        final service=DesktopMetadata(prefs,store:library);
        try{await service.clearCache();}finally{service.close();}
      }),child:DesktopHome(prefs:prefs,catalog:catalog,library:library));
  @override Widget build(BuildContext context)=>MaterialApp(
    title:'isme.gg Desktop',debugShowCheckedModeBanner:false,
    theme:DesktopStyle.theme(),home:enableProfileSetup?ProfileGate(prefs:prefs,tv:false,
      existingInstall:existingInstall,child:home()):home());
}

class DesktopHome extends StatefulWidget{
  final SharedPreferences prefs;
  final DesktopCatalog catalog;
  final DesktopLibrary? library;
  const DesktopHome({super.key,required this.prefs,required this.catalog,this.library});
  @override State<DesktopHome> createState()=>_DesktopHomeState();
}
class _DesktopHomeState extends State<DesktopHome>{
  OfflineDownloads? downloads;
  String? downloadsError;
  Future<void> loadDownloads()async{
    try{
      final manager=await DesktopOfflineTransfer.create();
      if(!mounted){manager?.dispose();return;}
      setState(()=>downloads=manager);
    } catch (error) {
      if (!mounted) return;
      setState(() => downloadsError = error is OfflineException
        ? error.message : 'Could not open offline storage.');
    }
  }
  Future<void> playOffline(BuildContext context,String path)async{
    if(requiredRelease!=null||knownRequired){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Update required. Return to Home to update isme.gg.')));return;}
    await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>DesktopLocalPlayer(path:path,prefs:widget.prefs)));
  }
  void openDownloads(){
    if(requiredRelease!=null||knownRequired){unawaited(checkUpdates(quiet:true));return;}
    final manager=downloads;
    if (manager != null) {
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => OfflinePage(manager: manager, play: playOffline))));
    } else if (downloadsError != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(downloadsError!)));
    }
  }
  static const storageKey='desktop.saved.v1';
  final search=TextEditingController(),searchFocus=FocusNode();
  final scroll=ScrollController();
  final saved=<String,Movie>{},watched=<String,Movie>{};
  DesktopPage page=DesktopPage.home;
  List<Movie> items=[],pinoy=[],korean=[],homeMovies=[],homeSeries=[];
  bool loading=true,moviesLoading=true,seriesLoading=true;
  String? error,moviesError,seriesError;
  bool saving=false,settings=false;
  String settingsSection='Interface';
  late final DesktopLibrary library=widget.library??DesktopLibrary.legacy(widget.prefs);
  late DesktopMetadata metadata=DesktopMetadata(widget.prefs,store:library,searchOnly:true);
  late final homeMetadata=HomeMetadataAdapter(widget.prefs);
  MetadataHome? serverHome;
  bool regionLoading=false;
  int regionGeneration=0;
  Future<void> refreshHomeMetadata()async{
    final run=++regionGeneration,region=CatalogRegion.current(widget.prefs);
    if(!homeMetadata.configured)return;
    if(!['All','Anime',regionalDiscoveryNames[region]].contains(filters.collection))setState(()=>filters=filters.copyWith(collection:'All'));
    bool current()=>mounted&&run==regionGeneration;
    void apply(MetadataHome? data){
      if(!current()||data==null||data.region!=region||HomeMetadataAdapter.snapshots(data).isEmpty)return;
      setState(()=>serverHome=data);
    }
    final cached=homeMetadata.cached(region);
    if(cached!=null){apply(cached);setState(()=>regionLoading=false);}
    else{setState(()=>regionLoading=serverHome?.region!=region);}
    final live=await homeMetadata.refresh(region);
    if(!current())return;
    apply(live);setState(()=>regionLoading=false);
  }
  Map<String,CatalogSnapshot> get serverShelves=>serverHome==null?{}:HomeMetadataAdapter.snapshots(serverHome!);
  List<Movie> serverRow(String key,List<Movie> fallback)=>serverShelves[key]?.movies??fallback;
  bool isServerTitle(Movie movie)=>serverShelves.values.any((row)=>row.movies.any((m)=>m.id==movie.id))||
    [...platformMovies,...platformSeries].any((m)=>m.id==movie.id);
  PlatformBrand activePlatform=PlatformBrand.all;
  List<WatchProvider> platforms=[];
  List<Movie> platformMovies=[],platformSeries=[],weeklyMovies=[],weeklySeries=[],weeklyAnime=[],recent=[],anime=[];
  bool platformsLoading=false,platformLoading=false,editorialLoading=false;
  String? platformError;
  int platformGeneration=0,metadataGeneration=0;
  String pageGenre='All';
  bool checkingUpdates=false,installingUpdate=false;
  Timer? updateTimer;
  DesktopRelease? requiredRelease;
  DateTime? lastUpdateCheck;
  bool get knownRequired=>DesktopUpdates.isUpgrade(DesktopUpdates.version,widget.prefs.getString(DesktopUpdates.requiredVersionKey)??'');
  bool get canOfferUpdate=>mounted&&!saving&&(ModalRoute.of(context)?.isCurrent??false);
  static final _holidayStartup=HolidayStartup();
  Future<void> showHoliday(Future<void> Function() acknowledge)async{
    if(!_holidayStartup.begin()){await acknowledge();return;}
    final local=await SharedPreferences.getInstance();
    if(!canOfferUpdate)return;
    if(!holidayDue(DateTime.now(),local.getInt(holidayLastShownDayKey))){
      await acknowledge();return;
    }
    final qr=await loadHolidayQr(packageAsset:true);
    if(!canOfferUpdate)return;
    if(!await _holidayStartup.claim(local,DateTime.now())||
        !canOfferUpdate||!holidayActive(DateTime.now()))return;
    await Navigator.of(context).push<void>(MaterialPageRoute(fullscreenDialog:true,
      builder:(_)=>HolidayScreen(tv:false,qr:qr,acknowledge:acknowledge)));
  }
  Future<void> updateOnStartup()async{
    if(!mounted||!DesktopUpdates.publicBuild)return;
    final pending=widget.prefs.getString(DesktopUpdates.pendingInstallerKey);
    if(pending!=null&&await DesktopUpdates.cleanInstaller(pending)){
      await widget.prefs.remove(DesktopUpdates.pendingInstallerKey);
    }
    if(!mounted)return;
    final previous=widget.prefs.getString(DesktopUpdates.acknowledgedKey);
    Future<void> acknowledge()async{
      if(!await widget.prefs.setString(DesktopUpdates.acknowledgedKey,DesktopUpdates.version))
        throw StateError('Could not save update acknowledgment');
    }
    try{
      // Version-specific owner-approved content on fresh install or upgrade.
      if(DesktopUpdates.version=='0.7.1'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV071(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.7.0'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV070(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.6.4'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV064(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.6.3'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV063(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.6.2'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV062(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version==holidayReleaseVersion){
        await showHoliday(acknowledge);
      }else if(DesktopUpdates.version=='0.6.0'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV060(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.5.4'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV054(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.5.3'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV053(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.5.2'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV052(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.5.1'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV051(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.5.0'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV050(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.4.10'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV0410(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.4.9'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV049(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.4.8'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV048(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.4.7'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV047(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.4.6'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV046(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.4.5'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV045(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.4.2'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV042(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.3.2'&&(previous==null||DesktopUpdates.isUpgrade(previous,DesktopUpdates.version))){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV032(widget.prefs,DesktopUpdates.version,previous!=null,acknowledge));
      }else if(DesktopUpdates.version=='0.3.0'&&previous==null){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          buildV030(widget.prefs,DesktopUpdates.version,false,acknowledge));
      }else if(DesktopUpdates.isUpgrade(previous,DesktopUpdates.version)){
        if(!canOfferUpdate)return;
        await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
          DesktopUpdateSuccessDialog(version:DesktopUpdates.version,acknowledge:acknowledge));
      }else if(previous==null){
        await acknowledge();
      }
    }catch(_){/* Retry acknowledgment on the next launch. */}
    if(mounted)await checkUpdates(quiet:true);
  }
  Future<void> checkUpdates({bool quiet=false})async{
    if(checkingUpdates||!canOfferUpdate)return;
    if(!DesktopUpdates.publicBuild){
      if(!quiet&&mounted)ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Updates are disabled in development previews.')));
      return;
    }
    checkingUpdates=true;
    try{
      lastUpdateCheck=DateTime.now();
      final release=requiredRelease??(knownRequired
        ?await showDialog<DesktopRelease>(context:context,barrierDismissible:false,builder:(_)=>const DesktopRequiredCheckDialog())
        :await DesktopUpdates.check());
      if(!mounted)return;
      if(release==null){
        await widget.prefs.remove(DesktopUpdates.requiredVersionKey);
        if(!canOfferUpdate)return;
        if(!quiet)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('You are up to date.')));
        return;
      }
      requiredRelease=release;
      await widget.prefs.setString(DesktopUpdates.requiredVersionKey,release.version);
      while(canOfferUpdate){
      final action=await showDialog<Object>(context:context,barrierDismissible:false,builder:(_)=>
        DesktopUpdateDialog(release:release,canInstall:DesktopUpdates.installedWindows&&release.verifiedDownload));
      if(action is File){
        installingUpdate=true;
        try{
          if(!canOfferUpdate)throw StateError('Playback or another task is active');
          await library.flush();
          if(!canOfferUpdate)throw StateError('Playback or another task is active');
          if(!await widget.prefs.setString(DesktopUpdates.pendingInstallerKey,action.path))
            throw StateError('Could not save update state');
          await DesktopUpdates.launchInstaller(action);
          exit(0);
        }catch(_){
          if(await DesktopUpdates.cleanInstaller(action.path)){
            await widget.prefs.remove(DesktopUpdates.pendingInstallerKey);
          }
          if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:Text('Could not start the update installer. Please retry.')));
        }finally{installingUpdate=false;}
      }
      if(!mounted)return;
      }
    }catch(_){
      if(!quiet&&mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not check for updates.')));
    }finally{checkingUpdates=false;}
  }
  String get region=>metadata.region;
  Widget? providerBadge(Movie m)=>metadata.platformsConfigured?DesktopProviderBadges(
    key:ValueKey('${m.id}:$region'),metadata:metadata,movie:m,region:region):null;
  Future<void> loadMetadata()async{
    final token=++metadataGeneration,service=metadata,country=region;
    if(!service.platformsConfigured)return;
    setState(()=>platformsLoading=true);
    try{
      final result=await service.platforms(country);
      if(mounted&&token==metadataGeneration)setState(()=>platforms=result);
    }catch(_){/* Keep brand tiles visible, without inventing availability. */}
    finally{if(mounted&&token==metadataGeneration)setState(()=>platformsLoading=false);}
  }
  Future<void> loadEditorial()async{
    final service=metadata,token=metadataGeneration;
    if(!service.configured)return;
    setState(()=>editorialLoading=true);
    Future<void> section(Future<List<Movie>> request,void Function(List<Movie>) apply)async{
      try{final result=await request;if(mounted&&token==metadataGeneration)setState(()=>apply(result));}catch(_){}
    }
    final now=DateTime.now();
    String date(DateTime d)=>d.toIso8601String().substring(0,10);
    await Future.wait([
      section(service.weekly('movie'),(r)=>weeklyMovies=r),
      section(service.weekly('tv'),(r)=>weeklySeries=r),
      section(service.weekly('tv',animeOnly:true),(r)=>weeklyAnime=r),
      section(service.discover('movie',{'primary_release_date.gte':date(now.subtract(const Duration(days:90))),
        'primary_release_date.lte':date(now),'sort_by':'primary_release_date.desc'}),(r)=>recent=r),
      section(Future.wait([service.discover('tv',{'with_genres':'16','with_original_language':'ja'}),
        service.discover('movie',{'with_genres':'16','with_original_language':'ja'})]).then((rows)=>unique(rows.expand((x)=>x))),(r)=>anime=unique([...r,...anime])),
    ]);
    if(mounted&&token==metadataGeneration)setState(()=>editorialLoading=false);
  }
  Future<void> selectPlatform(PlatformBrand brand)async{
    final token=++platformGeneration,service=metadata,country=region;
    DesktopPoster.dismissPreview();
    setState((){activePlatform=brand;platformMovies=[];platformSeries=[];platformError=null;
      platformLoading=brand.key!='all';});
    if(page==DesktopPage.search){debounce?.cancel();++generation;setState((){loading=false;error=null;});}
    if(brand.key=='all'){if(page==DesktopPage.search)unawaited(load());return;}
    try{
      final available=service.central.configured?platforms:platforms.isEmpty?await service.platforms(country):platforms;
      final result=await Future.wait([
        service.platformCatalog(brand,'movie',country,available),
        service.platformCatalog(brand,'tv',country,available),
      ]);
      if(!mounted||token!=platformGeneration)return;
      setState((){platformMovies=result[0];platformSeries=result[1];platformLoading=false;});
    }catch(_){
      if(mounted&&token==platformGeneration)setState((){platformError='Could not load ${brand.name} availability. Please retry later.';platformLoading=false;});
    }
  }
  Future<void> refreshMetadata()async{
    ++platformGeneration;
    setState((){activePlatform=PlatformBrand.all;platforms=[];platformMovies=[];platformSeries=[];
      platformError=null;platformLoading=false;weeklyMovies=[];weeklySeries=[];weeklyAnime=[];recent=[];anime=[];});
    await Future.wait([loadMetadata(),loadEditorial()]);
    if(mounted)unawaited(loadAnimeFallback());
  }
  Future<void> removeHistory(Movie m)async{
    final keys=library.getKeys().where((key)=>
      key.startsWith('desktop.resume.${m.id}:')||key.startsWith('desktop.duration.${m.id}:')||
      key=='desktop.lastEpisode.${m.id}').toList();
    final rows=(library.getStringList('desktop.watched.v1')??[]).where((row){
      try{return (jsonDecode(row) as Map)['id']!=m.id;}catch(_){return false;}
    }).toList();
    await library.apply({for(final key in keys)key:null,'desktop.watched.v1':rows});
    if(mounted)setState(readWatched);
  }
  Future<void> clearHistory()async{
    final approved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Clear watch history?'),content:const Text('Remove resume progress and Continue Watching. My List is kept.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Clear history'))]));
    if(approved!=true||!mounted)return;
    final keys=library.getKeys().where((k)=>k.startsWith('desktop.resume.')||
      k.startsWith('desktop.duration.')||k.startsWith('desktop.lastEpisode.')).toList();
    await library.apply({for(final key in keys)key:null,'desktop.watched.v1':null});
    if(mounted)setState(readWatched);
  }
  late bool sidebarCollapsed=widget.prefs.getBool('desktop.sidebarCollapsed')??false;
  void toggleSidebar(){
    DesktopPoster.dismissPreview();
    setState(()=>sidebarCollapsed=!sidebarCollapsed);
    unawaited(widget.prefs.setBool('desktop.sidebarCollapsed',sidebarCollapsed));
  }
  late bool reduceMotion=widget.prefs.getBool(desktopMotionKey)??false;
  Movie? selected;
  BrowseFilters filters=const BrowseFilters();
  int featuredIndex=0,generation=0,homeGeneration=0;
  double previousScroll=0;
  Timer? debounce;
  static const navIcons={
    DesktopPage.home:Icons.home_outlined,DesktopPage.search:Icons.search,
    DesktopPage.movies:Icons.movie_outlined,DesktopPage.series:Icons.tv_outlined,
    DesktopPage.anime:Icons.animation,DesktopPage.korean:Icons.favorite_border,
    DesktopPage.saved:Icons.bookmark_outline,
  };

  @override void initState(){
    super.initState();unawaited(loadDownloads());
    for(final row in library.getStringList(storageKey)??[]){
      try{final m=Movie.fromJson(jsonDecode(row) as Map<String,dynamic>);
        if(m.id.isNotEmpty&&m.title.isNotEmpty)saved[m.id]=m;}catch(_){}
    }
    readWatched();
    unawaited(refreshHomeMetadata().whenComplete((){
      if(!mounted)return;
      unawaited(loadRegional());unawaited(loadHome());unawaited(loadAnimeFallback());
      if(metadata.platformsConfigured)unawaited(refreshMetadata());
    }));
    if(DesktopUpdates.publicBuild){
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)unawaited(updateOnStartup());});
      updateTimer=Timer.periodic(const Duration(seconds:15),(_){
        if(mounted&&(requiredRelease!=null||knownRequired||lastUpdateCheck==null||DateTime.now().difference(lastUpdateCheck!)>=const Duration(minutes:15)))unawaited(checkUpdates(quiet:true));
      });
    }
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
  Future<void>? animeRequest;
  Future<void> loadAnimeFallback()=>animeRequest??=_loadAnimeFallback().whenComplete(()=>animeRequest=null);
  Future<void> _loadAnimeFallback()async{
    try{
      final result=await widget.catalog.browse(DesktopPage.anime);
      if(mounted)setState(()=>anime=unique([...anime,...result]));
    }catch(_){}
  }
  void readWatched(){
    watched.clear();
    for(final row in library.getStringList('desktop.watched.v1')??[]){
      try{final m=Movie.fromJson(jsonDecode(row) as Map<String,dynamic>);
        if(m.id.isNotEmpty&&m.title.isNotEmpty)watched[m.id]=m;}catch(_){}
    }
  }
  @override void dispose(){
    downloads?.dispose();DesktopPoster.dismissPreview();debounce?.cancel();updateTimer?.cancel();
    search.dispose();searchFocus.dispose();scroll.dispose();metadata.close();homeMetadata.close();widget.catalog.close();super.dispose();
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
    if(current==DesktopPage.search&&activePlatform.key!='all'){
      setState((){loading=false;error=null;});return;
    }
    if(current.collection){
      setState((){loading=false;error=null;});
      if(current==DesktopPage.anime&&anime.isEmpty){
        setState(()=>loading=true);
        await loadAnimeFallback();
        if(mounted&&request==generation&&page==current)setState(()=>loading=false);
      }
      return;
    }
    setState((){loading=true;error=null;});
    try{
      final genre=pageGenre;
      final selectedGenre=DesktopMetadata.genreNames.entries.where((entry)=>entry.value==genre).firstOrNull;
      final result=current==DesktopPage.search&&q.isNotEmpty&&metadata.configured
        ?unique((await Future.wait([
          widget.catalog.browse(current,query:q).catchError((Object _)=><Movie>[]),
          metadata.searchTitles(q).catchError((Object _)=><Movie>[]),
        ])).expand((batch)=>batch))
        :current!=DesktopPage.search&&genre!='All'&&metadata.configured&&selectedGenre!=null
        ?await metadata.discover(current==DesktopPage.series?'tv':'movie',{'with_genres':selectedGenre.key.toString()})
        :await widget.catalog.browse(current,query:q);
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
      page=next;selected=null;settings=false;featuredIndex=0;pageGenre='All';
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
    if(saving||installingUpdate)return saved.containsKey(movie.id);
    if(movie.id.startsWith('tmdb:')&&isServerTitle(movie)){
      try{movie=await homeMetadata.resolveTitle(movie);}catch(_){return false;}
      if(!mounted||saving||installingUpdate)return false;
    }
    saving=true;final wasSaved=saved.containsKey(movie.id);
    final updated=Map<String,Movie>.of(saved);
    if(wasSaved){updated.remove(movie.id);}else{updated[movie.id]=movie;}
    try{
      await library.apply({storageKey:updated.values.map((m)=>jsonEncode(m.toJson())).toList()});
      if(mounted)setState((){saved..clear()..addAll(updated);
        if(page==DesktopPage.saved)items=saved.values.toList();});
      return !wasSaved;
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save your list.')));
      return wasSaved;
    }finally{saving=false;}
  }
  Future<void> play(Movie movie,{String episode=''})async{
    if(installingUpdate)return;
    if(requiredRelease!=null||knownRequired){await checkUpdates(quiet:true);return;}
    DesktopPoster.dismissPreview();
    if(!DesktopNativeEngine.available){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Prepare the native desktop engine to watch online.')));return;
    }
    final catalog=widget.catalog;
    if(!movie.episodic&&catalog is CinemetaDesktopCatalog){
      try{movie=await catalog.withMovieRuntime(movie);}
      on FormatException{
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Movie metadata identity mismatch.')));
        return;
      }catch(_){/* Existing title/year/file guards still apply when runtime metadata is unavailable. */}
    }
    if(!mounted)return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>
      DesktopStreamPlayer(movie:movie,prefs:widget.prefs,library:library,episode:episode,
        loadEpisodes:movie.episodic&&catalog is CinemetaDesktopCatalog?()=>catalog.episodes(movie):null)));
    if(mounted){setState(readWatched);if(requiredRelease!=null||knownRequired)unawaited(checkUpdates(quiet:true));}
  }
  void details(Movie m){
    if(m.id.startsWith('tmdb:')&&!m.isEpisode){
      unawaited(openServerDetails(m));
      return;
    }
    showDetails(m);
  }
  Future<void> openServerDetails(Movie m)async{
    final request=++generation;
    try{
      final resolved=await homeMetadata.resolveTitle(m);
      if(mounted&&request==generation)showDetails(resolved);
    }catch(_){
      if(mounted&&request==generation)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Title details are unavailable.')));
    }
  }
  void showDetails(Movie m){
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
  List<Movie> unique(Iterable<Movie> rows){
    final seen=<String>{};return rows.where((m)=>seen.add(m.id)).toList();
  }
  List<Movie> get catalogRows=>unique([...homeMovies,...homeSeries,...items,...pinoy,...korean,...weeklyMovies,...weeklySeries,...recent,...anime,...platformMovies,...platformSeries]);
  Widget poster(Movie m,{int? rank})=>DesktopPoster(key:ValueKey(m.id),movie:m,saved:saved.containsKey(m.id),rank:rank,
    providerBadge:providerBadge(m),onOpen:()=>details(m),onSave:()=>unawaited(toggleSaved(m)));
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
    final movies=serverRow('weekly_movies',weeklyMovies),series=serverRow('weekly_tv',weeklySeries),
      released=serverRow('recent_home',recent);
    final cold=regionLoading&&serverHome==null;
    final displayedRegion=serverHome?.region??CatalogRegion.current(widget.prefs);
    final all=cold?<Movie>[]:unique([...movies,...series,...homeMovies,...homeSeries]);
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
          movie:m,saved:saved.containsKey(m.id),providerBadge:providerBadge(m),
          watchProgress:DesktopWatchProgress.read(widget.prefs,m.id,library.getString('desktop.lastEpisode.${m.id}')??'',library:library).fraction,
          onRemoveHistory:()=>unawaited(removeHistory(m)),onSave:()=>unawaited(toggleSaved(m)),onOpen:(){
            final episode=library.getString('desktop.lastEpisode.${m.id}')??'';
            if(DesktopNativeEngine.available&&(!m.episodic||episode.isNotEmpty)){unawaited(play(m,episode:episode));}
            else{details(m);}
          }))),
        SliverToBoxAdapter(child:DesktopPlatformCarousel(selected:activePlatform,providers:platforms,
          configured:metadata.platformsConfigured,loading:platformsLoading||platformLoading,region:region,
          onSelected:(brand)=>unawaited(selectPlatform(brand)))),
        if(activePlatform.key!='all')...[
          if(platformLoading)SliverToBoxAdapter(child:shelfSkeleton('${activePlatform.name} movies')),
          if(platformError!=null)SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(28),
            child:Row(children:[Expanded(child:Text(platformError!)),TextButton(onPressed:()=>unawaited(selectPlatform(activePlatform)),child:const Text('Retry'))]))),
          if(!platformLoading&&platformError==null&&platformMovies.isEmpty&&platformSeries.isEmpty)
            SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(28),child:Text('No verified ${activePlatform.name} subscription titles in $region.'))),
          SliverToBoxAdapter(child:CinemaShelf(title:'${activePlatform.name} movies',movies:platformMovies,poster:poster,onMore:()=>navigate(DesktopPage.search,preset:const BrowseFilters(format:'Movies')))),
          SliverToBoxAdapter(child:CinemaShelf(title:'${activePlatform.name} series',movies:platformSeries,poster:poster,onMore:()=>navigate(DesktopPage.search,preset:const BrowseFilters(format:'Series')))),
        ]else...[
        SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.symmetric(horizontal:28),child:HomeRegionSelector(prefs:widget.prefs,onChanged:()=>unawaited(refreshHomeMetadata()),loading:regionLoading))),
        SliverToBoxAdapter(child:cold?const CatalogShelfSkeleton(title:'Top 10 Movies This Week',ranked:true,tv:true,posterWidth:DesktopStyle.posterWidth,posterHeight:DesktopStyle.posterHeight):homeMovies.isEmpty&&movies.isEmpty&&moviesLoading?shelfSkeleton('Discover movies'):
          moviesError!=null&&homeMovies.isEmpty&&movies.isEmpty?shelfError(moviesError!):CinemaShelf(title:movies.length==10?'Top 10 movies this week · TMDB':movies.isNotEmpty?'Weekly trending movies':'Discover movies',
            movies:movies.isNotEmpty?movies:homeMovies,poster:(m)=>poster(m,rank:movies.length==10?movies.indexOf(m)+1:null),onMore:()=>navigate(DesktopPage.search,preset:const BrowseFilters(format:'Movies')))),
        SliverToBoxAdapter(child:cold?const CatalogShelfSkeleton(title:'Top 10 TV Shows This Week',ranked:true,tv:true,posterWidth:DesktopStyle.posterWidth,posterHeight:DesktopStyle.posterHeight):homeSeries.isEmpty&&series.isEmpty&&seriesLoading?shelfSkeleton('Series to explore'):
          seriesError!=null&&homeSeries.isEmpty&&series.isEmpty?shelfError(seriesError!):CinemaShelf(title:series.length==10?'Top 10 TV shows this week · TMDB':series.isNotEmpty?'Weekly trending series':'Series to explore',
            movies:series.isNotEmpty?series:homeSeries,poster:(m)=>poster(m,rank:series.length==10?series.indexOf(m)+1:null),onMore:()=>navigate(DesktopPage.search,preset:const BrowseFilters(format:'Series')))),
        if(!cold&&released.isNotEmpty)SliverToBoxAdapter(child:CinemaShelf(title:'Recently released',movies:released,poster:poster)),
        if(editorialLoading&&released.isEmpty)SliverToBoxAdapter(child:shelfSkeleton('Recently released')),
        if(displayedRegion=='PH')SliverToBoxAdapter(child:CinemaShelf(title:'Tatak Pinoy',movies:pinoy,poster:poster,
          onMore:()=>navigate(DesktopPage.search,preset:BrowseFilters(collection:homeMetadata.configured?'Pinoy':'Filipino')))),
        if(displayedRegion=='KR')SliverToBoxAdapter(child:CinemaShelf(title:'K-Drama Fever',movies:korean,poster:poster,
          onMore:()=>navigate(DesktopPage.korean))),
        if(displayedRegion=='JP')SliverToBoxAdapter(child:CinemaShelf(title:weeklyAnime.length==10?'Top 10 Anime This Week':weeklyAnime.isNotEmpty?'Weekly trending anime':'Anime Spotlight',
          movies:weeklyAnime.isNotEmpty?weeklyAnime:anime,poster:(m)=>poster(m,rank:weeklyAnime.length==10?weeklyAnime.indexOf(m)+1:null),
          onMore:()=>navigate(DesktopPage.anime))),
        if(serverHome!=null&&serverHome!.region!='GLOBAL')for(final entry in const {'region_movies':'Movies','region_tv':'TV'}.entries)
          if(serverShelves[entry.key]?.movies.isNotEmpty==true)SliverToBoxAdapter(child:CinemaShelf(title:'${entry.value} from ${CatalogRegion.labels[serverHome!.region]}',movies:serverShelves[entry.key]!.movies,poster:poster)),
        ],
        SliverToBoxAdapter(child:CinemaShelf(title:'My List',movies:saved.values.toList(),poster:poster,
          onMore:()=>navigate(DesktopPage.saved))),
      ]);
    });
  }
  Widget gridPage(){
    final contentRegion=CatalogRegion.current(widget.prefs);
    final regionalLabel=regionalDiscoveryNames[contentRegion];
    final scoped=homeMetadata.configured;
    final regionalTitles=serverHome?.region==contentRegion?unique([...(serverShelves['region_movies']?.movies??[]),...(serverShelves['region_tv']?.movies??[])]):<Movie>[];
    final collectionOptions=scoped?['All','Anime',if(regionalLabel!=null)regionalLabel]:const ['All','Filipino','Korean','Anime'];
    final regional=scoped?(filters.collection=='Anime'?anime:filters.collection==regionalLabel?regionalTitles:unique([...anime,...regionalTitles])):
      filters.collection=='Filipino'?pinoy:filters.collection=='Korean'?korean:
      filters.collection=='Anime'?anime:unique([...pinoy,...korean,...anime]);
    final q=search.text.trim().toLowerCase();
    final platformSearch=page==DesktopPage.search&&activePlatform.key!='all';
    final base=platformSearch?unique([...platformMovies,...platformSeries]).where((m)=>q.isEmpty||m.title.toLowerCase().contains(q)).toList():page==DesktopPage.search?unique([
      if(filters.collection=='All')...items,
      ...regional.where((m)=>q.isEmpty||m.title.toLowerCase().contains(q)),
      if(filters.collection!='All')...items,
    ]):switch(page){
      DesktopPage.anime=>anime,DesktopPage.korean=>korean,_=>items,
    };
    final shown=page==DesktopPage.search?filters.apply(base,
      filipino:pinoy.map((m)=>m.id).toSet(),korean:korean.map((m)=>m.id).toSet(),anime:anime.map((m)=>m.id).toSet(),
      regionalLabel:scoped?(regionalLabel??'__none__'):null,regionalIds:regionalTitles.map((m)=>m.id).toSet()):
      pageGenre=='All'||page==DesktopPage.saved?base:base.where((m)=>m.genre.split(',').any((g)=>g.trim()==pageGenre)).toList();
    return CustomScrollView(controller:scroll,slivers:[
      SliverToBoxAdapter(child:page==DesktopPage.search?DesktopSearchFilters(
        controller:search,focus:searchFocus,onQuery:searchChanged,filters:filters,
        available:base,collections:collectionOptions,onChange:(v){DesktopPoster.dismissPreview();setState(()=>filters=v);}):
        Padding(padding:const EdgeInsets.fromLTRB(24,20,24,18),child:Text(page.label,
          style:const TextStyle(fontSize:30,fontWeight:FontWeight.w700)))),
      if(page.collection)SliverToBoxAdapter(child:Padding(
        padding:const EdgeInsets.fromLTRB(24,0,24,12),child:Wrap(spacing:8,runSpacing:8,children:[
          for(final genre in ['All',...(base.expand((m)=>m.genre.split(','))
            .map((g)=>g.trim()).where((g)=>g.isNotEmpty).toSet().toList()..sort())])
            ChoiceChip(label:Text(genre),selected:pageGenre==genre,onSelected:(_)=>setState(()=>pageGenre=genre)),
        ]))),
      if(page==DesktopPage.movies||page==DesktopPage.series)SliverToBoxAdapter(child:Padding(
        padding:const EdgeInsets.fromLTRB(24,0,24,12),child:Wrap(spacing:8,runSpacing:8,children:[
          for(final genre in ['All',...(page==DesktopPage.movies?
            const ['Action','Adventure','Comedy','Drama','Horror','Romance','Science Fiction','Animation','Thriller']:
            const ['Action & Adventure','Comedy','Drama','Crime','Mystery','Sci-Fi & Fantasy','Animation','Documentary'])])
            ChoiceChip(label:Text(genre),selected:pageGenre==genre,onSelected:(_){
              setState(()=>pageGenre=genre);unawaited(load());
            }),
        ]))),
      if(page==DesktopPage.search&&metadata.platformsConfigured)SliverToBoxAdapter(child:Padding(
        padding:const EdgeInsets.fromLTRB(24,0,24,12),child:Wrap(spacing:14,runSpacing:8,
          crossAxisAlignment:WrapCrossAlignment.center,children:[
            const Text('Platform'),
            DropdownButton<String>(value:activePlatform.key,items:[for(final b in PlatformBrand.brands)
              DropdownMenuItem(value:b.key,child:Text(b.name))],onChanged:(key){
                if(key!=null)unawaited(selectPlatform(PlatformBrand.brands.firstWhere((b)=>b.key==key)));
              }),
            if(platformSearch)const Text('Search loaded regional subscription titles.',style:TextStyle(color:DesktopStyle.muted,fontSize:12)),
            if(platformSearch&&platformError!=null)TextButton(onPressed:()=>unawaited(selectPlatform(activePlatform)),child:const Text('Retry platform')),
          ]))),
      if(loading||platformSearch&&platformLoading)const SliverToBoxAdapter(child:LinearProgressIndicator(minHeight:2)),
      if(error!=null)SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(24),child:Row(children:[
        Expanded(child:Text(error!)),TextButton(onPressed:()=>unawaited(load()),child:const Text('Retry')),
      ]))),
      if(shown.isEmpty&&!loading&&!(platformSearch&&platformLoading)&&error==null)SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(48),
        child:Center(child:Text(page==DesktopPage.saved?'Your list is empty.':'No titles match your filters.')))),
      if(shown.isNotEmpty||loading||platformSearch&&platformLoading)SliverPadding(padding:const EdgeInsets.fromLTRB(24,14,24,24),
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
              const Flexible(child:Wordmark(size:20)),
              const SizedBox(width:5),
              const VersionPill(version:DesktopUpdates.version),
            ],
          ])))),
      if(!narrow)Align(alignment:compact?Alignment.center:Alignment.centerRight,
        child:Padding(padding:EdgeInsets.only(right:compact?0:14,bottom:8),
          child:IconButton(tooltip:compact?'Expand sidebar':'Collapse sidebar',onPressed:toggleSidebar,
            icon:Icon(compact?Icons.keyboard_double_arrow_right:Icons.keyboard_double_arrow_left,color:DesktopStyle.muted)))),
      Expanded(child:ListView(padding:const EdgeInsets.only(top:6),children:[
        if(!compact)const Padding(padding:EdgeInsets.fromLTRB(28,8,12,8),
          child:Text('DISCOVER',style:TextStyle(fontSize:11,letterSpacing:1.5,fontWeight:FontWeight.w600,color:DesktopStyle.muted))),
        for(final destination in [DesktopPage.home,DesktopPage.search,DesktopPage.movies,
          DesktopPage.series,DesktopPage.anime,DesktopPage.korean])
          railButton(destination.label,navIcons[destination]!,!settings&&page==destination,
            ()=>navigate(destination,focusSearch:destination==DesktopPage.search),compact),
        const SizedBox(height:20),
        if(!compact)const Padding(padding:EdgeInsets.fromLTRB(28,8,12,8),
          child:Text('LIBRARY',style:TextStyle(fontSize:11,letterSpacing:1.5,fontWeight:FontWeight.w600,color:DesktopStyle.muted))),
        railButton(DesktopPage.saved.label,navIcons[DesktopPage.saved]!,!settings&&page==DesktopPage.saved,()=>navigate(DesktopPage.saved),compact),
        if(downloads!=null||downloadsError!=null)railButton('Downloads',Icons.download_outlined,false,openDownloads,compact),
      ])),
      railButton('Settings',Icons.settings_outlined,settings,openSettings,compact),
      PresenceIndicator(compact:compact,color:DesktopStyle.muted),
      if(!compact)const Padding(padding:EdgeInsets.fromLTRB(28,12,14,20),
        child:Align(alignment:Alignment.centerLeft,child:Text('DESKTOP',style:TextStyle(fontSize:10,letterSpacing:2,color:DesktopStyle.muted)))),
      if(compact)const SizedBox(height:12),
    ])));
  Widget settingsPage()=>LayoutBuilder(builder:(context,box){
    const sections=['Interface','Playback','Subtitles','Catalog','Storage','About & Support'];
    final compact=box.maxWidth<650;
    final body=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(settingsSection,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w700)),
      const SizedBox(height:16),
      if(settingsSection=='Interface')...[
        ListTile(contentPadding:EdgeInsets.zero,
          leading:ProfileAvatar(avatar:LocalProfile.draft(widget.prefs).avatar,size:44),
          title:const Text('Local profile'),
          subtitle:Text('${LocalProfile.draft(widget.prefs).name} · ${CatalogRegion.labels[CatalogRegion.current(widget.prefs)]}'),
          trailing:const Icon(Icons.edit_outlined),onTap:()async{
            await editLocalProfile(context,widget.prefs,tv:false);
            if(mounted)setState((){});
          }),
        if(widget.prefs is ProfilePreferences)ListTile(contentPadding:EdgeInsets.zero,title:const Text('Switch profile'),
          trailing:const Icon(Icons.switch_account_outlined),onTap:()=> (widget.prefs as ProfilePreferences).onSwitch?.call())
        else ListTile(contentPadding:EdgeInsets.zero,title:const Text('Run setup again'),
          subtitle:const Text('Change your local profile without resetting your library'),
          trailing:const Icon(Icons.restart_alt),onTap:()async{
            await editLocalProfile(context,widget.prefs,tv:false,setupAgain:true);
            if(mounted)setState((){});
          }),
        const Divider(),
        SwitchListTile(contentPadding:EdgeInsets.zero,value:reduceMotion,onChanged:motion,title:const Text('Reduce motion'),
          subtitle:const Text('Disable decorative transitions and automatic hover previews.')),
        SwitchListTile(contentPadding:EdgeInsets.zero,value:!sidebarCollapsed,onChanged:(_)=>toggleSidebar(),
          title:const Text('Expanded sidebar'),subtitle:const Text('Show navigation labels on wide windows.')),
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
        const PresencePreference(),
      ]else if(settingsSection=='Playback')...[
        SwitchListTile(contentPadding:EdgeInsets.zero,
          title:const Text('Autoplay next episode'),
          subtitle:const Text('Prepare the next episode and continue when playback finishes.'),
          value:widget.prefs.getBool('desktop.autoplayNext')??true,
          onChanged:(value){unawaited(widget.prefs.setBool('desktop.autoplayNext',value));setState((){});}),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Keep screen awake'),
          subtitle:const Text('Prevent sleep while the video player is active.'),
          value:DesktopPlaybackPreferences.awake(widget.prefs),onChanged:(value){
            unawaited(widget.prefs.setBool(DesktopPlaybackPreferences.awakeKey,value));setState((){});
          }),
        const Divider(),
        ListTile(contentPadding:EdgeInsets.zero,title:Text(DesktopNativeEngine.available?'Native engine detected':'Native engine not prepared'),
          subtitle:const Text('The native engine runs on this computer. Media is not hosted by isme.gg.'),
          leading:const Icon(Icons.memory)),
      ]else if(settingsSection=='Subtitles')...[
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Preferred audio language'),
          subtitle:const Text('Uses embedded audio when available'),
          trailing:DropdownButton<String>(value:AppPreferences.audio(widget.prefs),
            items:[for(final item in AppPreferences.audioLanguages.entries)DropdownMenuItem(value:item.key,child:Text(item.value))],
            onChanged:(value){if(value!=null){unawaited(widget.prefs.setString(AppPreferences.audioLanguageKey,value));setState((){});}})),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Preferred subtitle language'),
          subtitle:const Text('Applied to the available embedded subtitle tracks.'),
          trailing:DropdownButton<String>(value:DesktopPlaybackPreferences.language(widget.prefs),
            items:[for(final item in DesktopPlaybackPreferences.languages.entries)
              DropdownMenuItem(value:item.key,child:Text(item.value))],
            onChanged:(value){if(value!=null){unawaited(widget.prefs.setString(DesktopPlaybackPreferences.languageKey,value));setState((){});}})),
        const Divider(),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Subtitle size'),
          trailing:DropdownButton<String>(value:DesktopPlaybackPreferences.size(widget.prefs),
            items:[for(final size in DesktopPlaybackPreferences.sizes.keys)DropdownMenuItem(value:size,child:Text(size))],
            onChanged:(value){if(value!=null){unawaited(widget.prefs.setString(DesktopPlaybackPreferences.sizeKey,value));setState((){});}})),
        const SizedBox(height:16),
        Container(width:double.infinity,padding:const EdgeInsets.all(24),color:Colors.black,
          child:Text('This is your subtitle preview.',textAlign:TextAlign.center,
            style:TextStyle(fontSize:DesktopPlaybackPreferences.sizes[DesktopPlaybackPreferences.size(widget.prefs)],
              color:Colors.white,backgroundColor:const Color(0xAA000000)))),
      ]else if(settingsSection=='Catalog')...[
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Content region'),
          subtitle:const Text('Catalog organization; search remains global'),
          trailing:DropdownButton<String>(value:CatalogRegion.current(widget.prefs),
            items:[for(final entry in CatalogRegion.labels.entries)DropdownMenuItem(value:entry.key,child:Text(entry.value))],
            onChanged:(value)async{
              if(value==null)return;
              try{await CatalogRegion.choose(widget.prefs,value);if(mounted){setState(()=>filters=filters.copyWith(collection:'All'));unawaited(refreshHomeMetadata());}}
              catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save catalog region.')));}
            })),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Availability region'),
          subtitle:const Text('Subscription catalogs and provider badges'),
          trailing:DropdownButton<String>(value:region,items:[for(final entry in DesktopMetadata.regions.entries)
            DropdownMenuItem(value:entry.key,child:Text(entry.value))],onChanged:(value)async{
              if(value==null||value==region)return;
              await widget.prefs.setString('desktop.region',value);
              if(mounted)await refreshMetadata();
            })),
        const Divider(),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Refresh metadata'),trailing:const Icon(Icons.refresh),
          onTap:()=>unawaited(refreshMetadata())),
        const Text('Subscription availability: JustWatch via TMDB. Metadata is not a playback source.',
          style:TextStyle(fontSize:12,color:DesktopStyle.muted)),
      ]else if(settingsSection=='Storage')...[
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Performance recovery'),
          subtitle:const Text('Clear temporary data while keeping your library and preferences.'),
          trailing:const Icon(Icons.speed),onTap:()=>showPerformanceRecovery(context,
            clear:widget.prefs is ProfilePreferences?(widget.prefs as ProfilePreferences).clearTemporary:()=>clearPerformanceCaches(metadata.clearCache))),
        const Divider(),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Clear catalog cache'),
          subtitle:const Text('Keeps watch history, preferences and My List.'),
          trailing:const Icon(Icons.cleaning_services_outlined),onTap:()async{
            await metadata.clearCache();if(mounted){await refreshMetadata();unawaited(loadHome());}
          }),
        const Divider(),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Clear watch history'),
          subtitle:const Text('Remove Continue Watching and saved playback positions.'),
          trailing:const Icon(Icons.history),onTap:()=>unawaited(clearHistory())),
        if(widget.prefs is ProfilePreferences)ListTile(contentPadding:EdgeInsets.zero,title:const Text('Clear local data'),
          subtitle:const Text('Clear this profile’s history, list and preferences; keep its identity and shared downloads.'),
          trailing:const Icon(Icons.delete_outline),onTap:()async{
            final approved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Clear local data?'),
              content:const Text('This permanently removes the selected profile’s viewing data. Other profiles and shared downloads are kept.'),
              actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Clear data'))]));
            if(approved==true&&mounted){try{await (widget.prefs as ProfilePreferences).onReset?.call();}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not clear profile data.')));}}
          }),
        const Divider(),
        const ListTile(contentPadding:EdgeInsets.zero,title:Text('Torrent session storage'),
          subtitle:Text('Disposable playback cache, with the existing 7 GiB file limit and free-space guard.')),
      ]else...[
        ListTile(contentPadding:EdgeInsets.zero,title:Text('isme.gg Desktop ${DesktopUpdates.version}'),
          subtitle:Text(DesktopUpdates.publicBuild?'Public build':'Development preview'),
          trailing:TextButton(onPressed:()=>unawaited(checkUpdates()),child:const Text('Check updates'))),
        const Divider(),
        const ListTile(contentPadding:EdgeInsets.zero,title:Text('Data credits'),
          subtitle:Text('The Movie Database (TMDB) API, not endorsed or certified by TMDB. Streaming availability: JustWatch via TMDB. Additional metadata: Cinemeta.')),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Show anti-resale notice'),value:SystemNotice.visible(widget.prefs),
          onChanged:(value)async{await SystemNotice.setVisible(widget.prefs,value);if(mounted)setState((){});}),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Report seller'),onTap:()=>launchUrl(Uri.parse('https://github.com/bastilavarias/isme.gg/issues/new'),mode:LaunchMode.externalApplication)),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Report a problem'),
          subtitle:const Text('Open GitHub in your browser. No logs are submitted automatically.'),
          trailing:const Icon(Icons.open_in_new),onTap:()async{
            const link='https://github.com/bastilavarias/isme.gg/issues/new';
            if(!await launchUrl(Uri.parse(link),mode:LaunchMode.externalApplication)){
              await Clipboard.setData(const ClipboardData(text:link));
              if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Issue link copied.')));
            }
          }),
        const Divider(),
        const ListTile(contentPadding:EdgeInsets.zero,title:Text('Keyboard shortcuts'),
          subtitle:Text('Ctrl+K Search / Ctrl+R Refresh / Escape Back')),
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
      return DesktopTitlePage(key:ValueKey(m.id),movie:m,prefs:widget.prefs,library:library,downloads:downloads,
        initialSaved:saved.containsKey(m.id),playbackAvailable:DesktopNativeEngine.available,
        catalog:widget.catalog,onSave:()=>toggleSaved(m),onPlay:(episode)=>play(m,episode:episode),
        availabilityCheck:(episode)=>DesktopNativeEngine.checkAvailability(m.id,m.title,episode:episode,year:m.year),
        onBack:back,related:matches.isNotEmpty?matches:fallback,
        relatedHeading:matches.isNotEmpty?'More like this':m.episodic?'Explore more series':'Explore more movies',
        relatedPoster:poster);
    }
    return page==DesktopPage.home?cinematicHome():gridPage();
  }
  @override Widget build(BuildContext context)=>MediaQuery(
    data:MediaQuery.of(context).copyWith(disableAnimations:reduceMotion||MediaQuery.disableAnimationsOf(context)),
    child:Scaffold(body:SafeArea(child:CallbackShortcuts(bindings:{
      const SingleActivator(LogicalKeyboardKey.keyK,control:true):()=>navigate(DesktopPage.search,focusSearch:true),
      const SingleActivator(LogicalKeyboardKey.keyR,control:true):()=>unawaited(load()),
      const SingleActivator(LogicalKeyboardKey.escape):back,
    },child:Focus(autofocus:true,child:LayoutBuilder(builder:(context,box){
      final narrow=box.maxWidth<640;
      final compact=narrow||sidebarCollapsed;
      return Row(children:[
        rail(compact,narrow),
        Expanded(child:Column(children:[
          if(compact)const Align(alignment:Alignment.centerLeft,child:Padding(padding:EdgeInsets.all(6),child:VersionPill(version:DesktopUpdates.version))),
          SystemNotice(prefs:widget.prefs,onReport:()=>launchUrl(Uri.parse('https://github.com/bastilavarias/isme.gg/issues/new'),mode:LaunchMode.externalApplication)),
          Expanded(child:NotificationListener<ScrollNotification>(
            onNotification:(notification){if(notification is ScrollStartNotification)DesktopPoster.dismissPreview();return false;},
            child:content())),
          if(downloads!=null)Align(alignment:Alignment.bottomRight,child:ConstrainedBox(
            constraints:const BoxConstraints(maxWidth:420),child:OfflineTray(manager:downloads!,onOpen:openDownloads))),
        ])),
      ]);
    }))))));
}

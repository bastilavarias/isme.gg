import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import '../features/music/music_queue.dart';
import '../features/music/music_catalog_page.dart';
import '../features/music/music_catalog_repository.dart';
import '../features/music/now_playing_page.dart';
import '../features/music/native_music_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'addon_package.dart';
import '../features/music/local_audio_page.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'addon_store.dart';
import 'music_provider.dart';

class AddonScreen extends StatefulWidget {
  const AddonScreen({super.key});
  @override State<AddonScreen> createState()=>_AddonScreenState();
}
class _AddonScreenState extends State<AddonScreen> {
  final store=AddonStore.instance;
  String? version,pending,status;
  bool busy=true;
  @override void initState(){super.initState();unawaited(refresh(auto:true));}
  Future<void> refresh({bool auto=false,bool install=false}) async {
    if(mounted)setState(()=>busy=true);
    try {
      if(auto||install)await store.check(install:install);
      final installed=await store.installedVersion(), next=await store.pendingVersion();
      if(mounted)setState((){version=installed;pending=next;status=null;});
    }catch(_){
      final installed=await store.installedVersion(), next=await store.pendingVersion();
      if(mounted)setState((){version=installed;pending=next;status='Could not check for add-on updates. Try again.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> open() async {
    setState(()=>busy=true);
    try {
      final launch=await store.launch();
      if(!mounted)return;
      await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>_MusicRuntime(launch:launch)));
    }catch(_){if(mounted)setState(()=>status='Music could not launch. Check for an update to restore YouTube.');}
    finally {if(mounted){setState(()=>busy=false);unawaited(refresh());}}
  }
  @override Widget build(BuildContext context)=>ListView(
    padding:const EdgeInsets.all(16),children:[
      Text('Add-ons',style:Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height:12),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[const Icon(Icons.music_note,size:32),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('isme.gg Music',style:TextStyle(fontWeight:FontWeight.w600,fontSize:18)),
          Text(version==null?'Beta · Not installed':'Beta · $version'),
        ]))]),
        const SizedBox(height:12),
        Text(version == null || version == '0.0.1' || version == '0.0.2' ? 'Optional Music beta. Install the latest compatible package to explore.' : 'Search and play tracks inside Music, with your saved library and queue.'),
        if(pending!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text('Ready to activate: $pending')),
        if(status!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(status!)),
        const SizedBox(height:12),
        if(busy)const LinearProgressIndicator()
        else Wrap(spacing:8,runSpacing:8,children:[
          if(version==null)FilledButton(onPressed:()=>refresh(install:true),child:const Text('Install beta'))
          else ...[
            FilledButton(onPressed:open,child:const Text('Open')),
            OutlinedButton(onPressed:()=>refresh(auto:true),child:const Text('Check updates')),
            TextButton(onPressed:()async{setState(()=>busy=true);try{await store.uninstall();}finally{if(mounted)await refresh();}},child:const Text('Uninstall')),
          ],
        ]),
      ]))),
    ]);
}

class _MusicRuntime extends StatefulWidget {
  final AddonLaunch launch;
  const _MusicRuntime({required this.launch});
  @override State<_MusicRuntime> createState()=>_MusicRuntimeState();
}
class _MusicRuntimeState extends State<_MusicRuntime> {
  WebViewController? controller;
  Timer? deadline;
  bool ready=false,failed=false,finishing=false,providerBusy=false;
  bool _allowExit=false,_backBusy=false;
  final _music=NativeMusicController.instance;
  bool _sendingState=false;
  String? _reportedTrack;
  Future<void> _musicChanged()async{
    if(!mounted||!ready||_sendingState)return;
    _sendingState=true;
    try{
      final state=_music.state,track=state.track;
      if(track!=null&&_reportedTrack!=track.id){
        _reportedTrack=track.id;
        await _trackUpdate(track,save:false);
      }
      await _sendUi('IsmeAudioState',state.ui);
    }catch(_){}finally{_sendingState=false;}
  }
  Future<void> _openPlayer(MusicQueue queue,{bool existing=false})async{
    if(!mounted)return;
    final action=await Navigator.of(context).push<MusicPlayerAction>(MaterialPageRoute(
      builder:(_)=>MusicNowPlayingPage(queue:queue,controller:_music,startImmediately:!existing,onSave:_toggleSaved,onIsSaved:_isSaved),
    ));
    if(action!=null&&mounted){
      await controller?.runJavaScript('if(typeof window.IsmeTrackMenu==="function")window.IsmeTrackMenu(JSON.parse(${jsonEncode(jsonEncode(action.track.saved))}),${jsonEncode(action.action)});');
    }
  }
  bool get _standalone=>compareAddonVersions(widget.launch.version,'0.0.8')>=0;
  Future<void> _exit()async{
    if(!mounted||ModalRoute.of(context)?.isCurrent!=true)return;
    await _music.command('stop');
    if(!mounted)return;
    setState(()=>_allowExit=true);
    await WidgetsBinding.instance.endOfFrame;
    if(mounted&&ModalRoute.of(context)?.isCurrent==true)Navigator.of(context).pop();
  }
  Future<void> _applyMusicFonts(WebViewController c)async{
    if(!_standalone)return;
    try{
      final normal=await rootBundle.load('assets/fonts/Poppins-Regular.ttf');
      final bold=await rootBundle.load('assets/fonts/Poppins-SemiBold.ttf');
      String face(ByteData bytes,String weight)=>"@font-face{font-family:Poppins;src:url(data:font/ttf;base64,${base64Encode(bytes.buffer.asUint8List(bytes.offsetInBytes,bytes.lengthInBytes))}) format('truetype');font-weight:$weight;font-display:swap;}";
      final css=face(normal,'100 500')+face(bold,'600 900');
      if(mounted)await c.runJavaScript('(function(){const s=document.createElement("style");s.textContent=${jsonEncode(css)};document.head.appendChild(s);})()');
    }catch(_){}
  }
  Future<void> _sendUi(String name,Object data)async{
    if(!mounted||!ready)return;
    try{await controller?.runJavaScript('if(typeof window.$name==="function")window.$name(JSON.parse(${jsonEncode(jsonEncode(data))}));');}catch(_){}
  }
  Future<void> _back()async{
    if(_backBusy||!mounted)return;
    _backBusy=true;
    try{
      final c=controller;
      if(c!=null&&ready){
        try{
          final handled=await c.runJavaScriptReturningResult('typeof window.IsmeMusicBack==="function"&&window.IsmeMusicBack()');
          if(handled==true||handled.toString()=='true')return;
        }catch(_){}
      }
      await _exit();
    }finally{_backBusy=false;}
  }
  MusicCatalogRepository? _catalog;
  Future<MusicCatalogRepository>? _catalogLoading;
  int _catalogInflight=0;
  Future<MusicCatalogRepository> _repository()async{
    final existing=_catalog;
    if(existing!=null)return existing;
    final pending=_catalogLoading;
    if(pending!=null)return pending;
    final next=musicCatalogCredentials().then((credentials){
      final repository=MusicCatalogRepository(credentials:credentials);
      if(!mounted){repository.close();throw StateError('Music closed');}
      return _catalog=repository;
    });
    _catalogLoading=next;
    try{return await next;}finally{_catalogLoading=null;}
  }
  Future<void> _catalogReply(Map<String,dynamic> payload)async{
    final c=controller;if(c==null||!mounted||!ready)return;
    await c.runJavaScript('if(typeof window.IsmeCatalogResult==="function")window.IsmeCatalogResult(JSON.parse(${jsonEncode(jsonEncode(payload))}));');
  }
  Future<void> catalogAction(JavaScriptMessage message)async{
    if(!ready||!mounted||message.message.length>1024||_catalogInflight>=8)return;
    int? request;
    var counted=false;
    try{
      final data=jsonDecode(message.message);
      if(data is! Map||data['request'] is! int||data['query'] is! String)return;
      request=data['request'] as int;
      final query=data['query'] as String;
      if(request<0||request>1000000000||query.length>160)return;
      _catalogInflight++;counted=true;
      final repository=await _repository();
      final result=await repository.discover(query);
      await _catalogReply({'request':request,'source':result.source,'notice':result.notice,
        'tracks':result.tracks.take(100).map((t)=>{...t.track.saved,'category':t.category}).toList()});
    }catch(_){
      if(request!=null){try{await _catalogReply({'request':request,'error':'Music catalog unavailable. Check your connection and retry.'});}catch(_){}}
    }finally{if(counted)_catalogInflight--;}
  }
  Future<void> providerAction(JavaScriptMessage message) async {
    if (!ready || !mounted || providerBusy) return;
    providerBusy = true;
    try {
      if(message.message.length>65536)throw const FormatException('Music request is too large');
      final data=jsonDecode(message.message);
      if(data is Map&&data['action']=='exit'){
        await _exit();
      }else if(data is Map&&data['action']=='share'){
        final id=data['value'];
        if(id is! String||!validMusicVideoId(id))throw const FormatException('Invalid track');
        await const MethodChannel('gg.isme/music_addon').invokeMethod<void>('shareTrack',{'id':id});
      }else if(data is Map&&data['action']=='localAudio'){
        await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Theme(data:ThemeData.dark(useMaterial3:true),child:const MusicLocalAudioPage())));
      }else if(data is Map&&data['action']=='updates'){
        String notice;
        try{
          await AddonStore.instance.check();
          final pending=await AddonStore.instance.pendingVersion();
          notice=pending==null?'Music is up to date.':'Music $pending is ready. Reopen the add-on to activate.';
        }catch(_){notice='Could not check updates. Try again.';}
        if(mounted)await controller?.runJavaScript('if(typeof window.IsmeMusicUpdate==="function")window.IsmeMusicUpdate(${jsonEncode(notice)});');
      }else if(data is Map && data['action']=='play'){
        final queue=MusicQueue.fromMessage(message.message);
        await _openPlayer(queue);
      }else if(data is Map&&data['action']=='openPlayer'){
        final state=_music.state;
        if(state.track!=null)await _openPlayer(MusicQueue(state.tracks,state.index,source:state.source,autoplay:state.autoplay),existing:true);
      }else if(data is Map&&data['action']=='queueNext'){
        final item=data['value'];
        if(item is! Map||item['id'] is! String||item['label'] is! String)throw const FormatException('Invalid track');
        final track=MusicTrack(item['id'] as String,item['label'] as String,channel:item['channel'] is String?item['channel'] as String:'');
        final added=await _music.enqueueNext(track);
        await _sendUi('IsmeQueueNotice',added?'Added to queue':'Cannot add this track to the current queue.');
      }else if(data is Map&&data['action']=='setAutoplay'){
        if(data['value'] is! bool)throw const FormatException('Invalid autoplay setting');
        await _music.command('autoplay',value:data['value']==true?1:0);
      }else if(data is Map&&data['action']=='audioToggle'){
        await _music.command(_music.state.phase=='error'?'retry':'toggle');
      }else{
        final request=MusicAction.parse(message.message);
        if(request.action!='browse'&&request.action!='search')throw const FormatException('Unsupported music request');
        final credentials=await musicCatalogCredentials();
        if(!mounted)return;
        final repository=MusicCatalogRepository(credentials:credentials);
        await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>MusicCatalogPage(
          query:request.action=='search'?request.value:'',
          origin:'',repository:repository,
          onSave:(track)=>_catalogUpdate(track,save:true),
          onOpened:(track)=>_catalogUpdate(track,save:false),
        )));
      }
    } on FormatException catch(e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));
    } catch (_) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open music. Try again.')));
    } finally {providerBusy=false;}
  }
  Future<bool> _isSaved(MusicTrack track)async{
    if(!mounted||!ready||controller==null)return false;
    try{
      final result=await controller!.runJavaScriptReturningResult('typeof window.IsmeCatalogIsSaved==="function"&&window.IsmeCatalogIsSaved(${jsonEncode(track.id)})');
      return result==true||result.toString()=='true';
    }catch(_){return false;}
  }
  Future<bool> _toggleSaved(MusicTrack track)async{
    if(!mounted||!ready||controller==null)return false;
    final item=jsonEncode(jsonEncode(track.saved));
    try{
      final result=await controller!.runJavaScriptReturningResult(
        '(function(){const item=JSON.parse($item);if(typeof window.IsmeCatalogToggleSaved==="function")return window.IsmeCatalogToggleSaved(item);if(typeof window.IsmeCatalogSave==="function")return window.IsmeCatalogSave(item);return false;})()');
      return result==true||result.toString()=='true';
    }catch(_){return false;}
  }
  Future<bool> _catalogUpdate(MusicCatalogTrack track,{required bool save})=>_trackUpdate(track.track,save:save);
  Future<bool> _trackUpdate(MusicTrack track,{required bool save})async{
    final c=controller;
    if(c==null||!ready||!mounted)return false;
    // Only our verified, local package receives metadata. No provider page or remote JS.
    final item=jsonEncode(jsonEncode(track.saved));
    final handler=save?'IsmeCatalogSave':'IsmeCatalogRecent';
    final legacy=save
      ? 'if(typeof window.save==="function"){window.save(item);return true;}'
      : 'if(typeof recent!=="undefined"&&typeof persist==="function"&&typeof render==="function"){recent=[item,...recent.filter(x=>x.id!==item.id)].slice(0,30);persist("recent",recent);render();return true;}';
    final result=await c.runJavaScriptReturningResult(
      '(function(){const item=JSON.parse($item);if(typeof window.$handler==="function")return window.$handler(item);$legacy return false;})()',
    );
    return result==true||result.toString()=='true';
  }
  @override void initState(){super.initState();_music.addListener(_onMusicState);_music.observe();unawaited(start());}
  void _onMusicState()=>unawaited(_musicChanged());
  Future<void> start() async {
    try {
      final c=WebViewController();
      await c.setJavaScriptMode(JavaScriptMode.unrestricted);
      await c.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest:(r)=>(r.url=='about:blank'||r.url==musicLocalOrigin)?NavigationDecision.navigate:NavigationDecision.prevent,
        onWebResourceError:(e){if(e.isForMainFrame==true)unawaited(fail());},
      ));
      await c.addJavaScriptChannel('IsmeAddonReady',onMessageReceived:(message)async{
        if(message.message!='ready'||failed||ready||finishing||!mounted)return;
        finishing=true;
        try{
          await AddonStore.instance.ready(widget.launch);deadline?.cancel();
          if(mounted){
            setState(()=>ready=true);
            unawaited(_applyMusicFonts(c));
            unawaited(_musicChanged());
            try{await c.runJavaScript('if(typeof window.IsmeCatalogStart==="function")window.IsmeCatalogStart();');}catch(_){}
          }
        }
        catch(_){finishing=false;await fail();}
      });
      await c.addJavaScriptChannel('IsmeMusic',onMessageReceived:providerAction);
      await c.addJavaScriptChannel('IsmeCatalog',onMessageReceived:catalogAction);
      if(!mounted)return;
      setState(()=>controller=c);
      deadline=Timer(const Duration(seconds:15),()=>unawaited(fail()));
      await c.loadHtmlString(widget.launch.html,baseUrl:musicLocalOrigin);
    }catch(_){await fail();}
  }
  Future<void> fail() async {
    if(failed||ready||finishing)return;
    failed=true;deadline?.cancel();
    try{await AddonStore.instance.reject(widget.launch);}finally{if(mounted)setState(()=>controller=null);}
  }
  @override void dispose(){deadline?.cancel();_music.removeListener(_onMusicState);_music.stopObserving();unawaited(_music.command('stop'));_catalog?.close();if(!ready&&!finishing)unawaited(AddonStore.instance.reject(widget.launch));super.dispose();}
  @override Widget build(BuildContext context)=>PopScope(
    canPop:_allowExit,
    onPopInvokedWithResult:(didPop,_) {if(!didPop)unawaited(_back());},
    child:Scaffold(
      backgroundColor:const Color(0xff121212),
      appBar:_standalone&&ready&&!failed?null:AppBar(backgroundColor:const Color(0xff121212),foregroundColor:Colors.white,
        leading:IconButton(tooltip:'Back',onPressed:()=>unawaited(_back()),icon:const Icon(Icons.arrow_back)),
        title:Text('Music · ${widget.launch.version}',style:const TextStyle(fontSize:13)),toolbarHeight:40),
      body:AnnotatedRegion<SystemUiOverlayStyle>(value:SystemUiOverlayStyle.light.copyWith(statusBarColor:const Color(0xff121212),systemNavigationBarColor:const Color(0xff121212)),child:failed?const Center(child:Text('Music failed to initialize. Reopen to use the previous version.')):
        controller==null?const Center(child:CircularProgressIndicator()):SafeArea(top:_standalone&&ready,bottom:true,child:WebViewWidget(controller:controller!))),
    ),
  );
}

import 'dart:async';
import 'dart:convert';
import '../features/music/music_queue.dart';
import '../features/music/now_playing_page.dart';
import '../features/music/youtube_music_player.dart';
import 'package:flutter/material.dart';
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
    }catch(_){if(mounted)setState(()=>status='Music could not launch. Check for an update.');}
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
        Text(version == null || version == '0.0.1' || version == '0.0.2' ? 'Optional Music beta. Install the latest compatible package to explore.' : 'Discover music, save links and open the official YouTube player.'),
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
  Future<void> providerAction(JavaScriptMessage message) async {
    if (!ready || !mounted || providerBusy) return;
    providerBusy = true;
    try {
      if(message.message.length>32768)throw const FormatException('Music request is too large');
      final data=jsonDecode(message.message);
      if(data is Map && data['action']=='play'){
        final queue=MusicQueue.fromMessage(message.message);
        final origin=await musicEmbedOrigin();
        if(!mounted)return;
        await Navigator.of(context).push(MaterialPageRoute(
          builder:(_)=>MusicNowPlayingPage(queue:queue,origin:origin),
        ));
      }else{
        final request=MusicAction.parse(message.message);
        final id=await openNativeMusic(request,widget.launch.html);
        if(id!=null&&validMusicVideoId(id)&&mounted){
          final origin=await musicEmbedOrigin();
          if(!mounted)return;
          await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>MusicNowPlayingPage(
            queue:MusicQueue([MusicTrack(id,'YouTube track · $id')],0),origin:origin,
          )));
        }
      }
    } on FormatException catch(e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));
    } catch (_) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open music. Try again.')));
    } finally {providerBusy=false;}
  }
  @override void initState(){super.initState();unawaited(start());}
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
        try{await AddonStore.instance.ready(widget.launch);deadline?.cancel();if(mounted)setState(()=>ready=true);}
        catch(_){finishing=false;await fail();}
      });
      await c.addJavaScriptChannel('IsmeMusic',onMessageReceived:providerAction);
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
  @override void dispose(){deadline?.cancel();if(!ready&&!finishing)unawaited(AddonStore.instance.reject(widget.launch));super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text('Music · ${widget.launch.version}')),
    body:failed?const Center(child:Text('Music failed to initialize. Reopen to use the previous version.')):
      controller==null?const Center(child:CircularProgressIndicator()):WebViewWidget(controller:controller!),
  );
}

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'app_preferences.dart';
import 'cinema_decoder.dart';
import 'design.dart';
import 'engine.dart';
import 'offline_player_loading.dart';
import 'playback_screen_guard.dart';
import 'player_preferences.dart';

/// Local media only: no source resolution, torrent session or network subtitles.
class OfflineCinemaPlayer extends StatefulWidget {
  const OfflineCinemaPlayer({super.key,required this.path,required this.title,
    required this.resumeKey,required this.engine,required this.prefs});
  final String path,title,resumeKey;
  final NativeEngine engine;
  final SharedPreferences prefs;
  @override State<OfflineCinemaPlayer> createState()=>_OfflineCinemaPlayerState();
}
class _OfflineCinemaPlayerState extends State<OfflineCinemaPlayer> with WidgetsBindingObserver {
  CinemaDecoder? _decoder;
  bool _ready=false,_failed=false,_controls=true,_zoom=false,_fullscreen=true;
  bool _foreground=true,_closing=false,_menuOpen=false;
  Timer? _hide;
  double? _scrub;
  double? _tapX;
  int _lastSaved=-1;
  Future<void> _displayWork=Future.value();
  late final _guard=PlaybackScreenGuard(widget.engine.setPlaybackScreenOn,onFailure:(){});
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _display(true);
    unawaited(_open());
  }
  void _display(bool fullscreen){
    _displayWork=_displayWork.then((_)async{
      try{
        await SystemChrome.setPreferredOrientations(fullscreen?
          [DeviceOrientation.landscapeLeft,DeviceOrientation.landscapeRight]:[]);
        await SystemChrome.setEnabledSystemUIMode(fullscreen?SystemUiMode.immersiveSticky:SystemUiMode.edgeToEdge);
      }catch(_){/* Device may restrict orientation or immersive mode. */}
    });
  }
  Future<void> _release(CinemaDecoder decoder)async{
    decoder.removeListener(_changed);
    try{await decoder.release().timeout(const Duration(seconds:8));}catch(_){}
  }
  Future<void> _open()async{
    final useNative=AppPreferences.decoder(widget.prefs)=='cinema';
    for(final native in [if(useNative)true,false]){
      if(!mounted||_closing)return;
      CinemaDecoder? candidate;
      try{
        final decoder=native?NativeCinemaDecoder(Uri.file(widget.path),const {},tv:false,
          embeddedSubtitleLanguage:AppPreferences.subtitles(widget.prefs)):
          CompatibilityDecoder(VideoPlayerController.file(File(widget.path)));
        candidate=decoder;
        _decoder=decoder;
        await decoder.initialize().timeout(const Duration(seconds:35));
        if(!mounted||_closing)return;
        final saved=Duration(milliseconds:widget.prefs.getInt(widget.resumeKey)??0);
        if(saved>Duration.zero&&saved<decoder.value.duration-const Duration(seconds:10)){
          await decoder.seekTo(saved);
        }
        if(!mounted||_closing)return;
        decoder.addListener(_changed);
        setState(()=>_ready=true);
        await decoder.play();
        if(!mounted||_closing)return;
        _showControls();
        return;
      }catch(_){
        if(!mounted||_closing)return;
        if(candidate!=null){
          _decoder=null;
          _guard.update(false);
          if(_ready||_failed)setState((){_ready=false;_failed=false;});
          await _release(candidate);
        }
      }
    }
    if(mounted&&!_closing)setState(()=>_failed=true);
  }
  void _changed(){
    final v=_decoder?.value;
    if(v==null||!_ready||_closing)return;
    _guard.update(_foreground&&v.isPlaying&&AppPreferences.awake(widget.prefs));
    if(v.hasError){
      _guard.update(false);
      if(mounted&&!_failed){
        setState(()=>_failed=true);
        unawaited(_decoder!.pause().catchError((Object _){}));
      }
      return;
    }
    if(v.isCompleted){if(_lastSaved!=0)_save(force:true);if(mounted&&!_controls)setState(()=>_controls=true);return;}
    _save();
  }
  void _save({bool force=false}){
    final v=_decoder?.value;
    if(!_ready||v==null||v.hasError||v.duration<=Duration.zero)return;
    final end=v.isCompleted||v.position>=v.duration-const Duration(seconds:5);
    final position=end?0:v.position.inMilliseconds;
    if(!force&&(_lastSaved-position).abs()<10000)return;
    _lastSaved=position;
    unawaited(widget.prefs.setInt(widget.resumeKey,position).then<void>((_){}).catchError((Object _){}));
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    _foreground=state==AppLifecycleState.resumed;
    if(!_foreground){_save(force:true);_guard.update(false);}
    else _changed();
  }
  void _showControls(){
    if(!mounted||_closing)return;
    _hide?.cancel();
    if(!_controls)setState(()=>_controls=true);
    if(!_menuOpen)_hide=Timer(const Duration(seconds:4),(){
      if(mounted&&!_closing&&_scrub==null&&(_decoder?.value.isPlaying??false)){
        setState(()=>_controls=false);
      }
    });
  }
  void _toggleControls(){
    if(_controls){_hide?.cancel();setState(()=>_controls=false);}
    else _showControls();
  }
  Future<void> _action(Future<void> Function() action)async{
    try{await action();}
    catch(_){if(mounted&&!_closing)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Playback action unavailable.')));}
    if(mounted&&!_closing)_showControls();
  }
  void _seek(Duration value){
    final c=_decoder;
    if(c==null)return;
    final target=Duration(milliseconds:value.inMilliseconds.clamp(0,c.value.duration.inMilliseconds).toInt());
    unawaited(_action(()=>c.seekTo(target)));
  }
  Future<void> _audio()async{
    final c=_decoder;
    if(c==null)return;
    _menuOpen=true;_hide?.cancel();
    try{
      final tracks=await c.getAudioTracks();
      if(!mounted)return;
      if(tracks.isEmpty){
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('No selectable audio tracks.')));
        return;
      }
      final id=await showDialog<String>(context:context,builder:(ctx)=>SimpleDialog(title:const Text('Audio tracks'),children:[
        for(final t in tracks)SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,t.id),
          child:Text((t.isSelected?'✓  ':'')+(audioTrackLabel(t).isEmpty?'Track ${t.id}':audioTrackLabel(t)))),
      ]));
      if(id!=null&&mounted)await c.selectAudioTrack(id);
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Audio selection unavailable.')));}
    finally{_menuOpen=false;_showControls();}
  }
  Future<void> _subtitles()async{
    final c=_decoder;
    if(c is! NativeCinemaDecoder)return;
    _menuOpen=true;_hide?.cancel();
    try{
      final tracks=c.embeddedSubtitleTracks;
      final options=<String,String>{'no':'Off','auto':'Automatic',
        for(final t in tracks.where((t)=>t.id!='auto'&&t.id!='no'))
          t.id:[t.title,t.language].whereType<String>().where((s)=>s.trim().isNotEmpty).join(' · ')};
      final id=await showDialog<String>(context:context,builder:(ctx)=>SimpleDialog(title:const Text('Embedded subtitles'),children:[
        for(final e in options.entries)SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,e.key),
          child:Text((e.key==c.selectedEmbeddedSubtitle?'✓  ':'')+(e.value.isEmpty?'Track ${e.key}':e.value))),
      ]));
      if(id!=null&&mounted)await c.selectEmbeddedSubtitle(id);
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Subtitle selection unavailable.')));}
    finally{_menuOpen=false;_showControls();}
  }
  String _time(Duration d){
    String two(int n)=>n.toString().padLeft(2,'0');
    return '${two(d.inHours)}:${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  }
  Widget _button(String tip,IconData icon,VoidCallback callback)=>IconButton(
    color:Colors.white,tooltip:tip,onPressed:callback,icon:Icon(icon));
  @override void dispose(){
    _closing=true;_hide?.cancel();_save(force:true);
    WidgetsBinding.instance.removeObserver(this);_guard.dispose();
    _display(false);
    final c=_decoder;
    if(c!=null)unawaited(_release(c));
    super.dispose();
  }
  @override Widget build(BuildContext context){
    final c=_decoder;
    return Scaffold(backgroundColor:Colors.black,body:Stack(fit:StackFit.expand,children:[
      if(_ready&&c!=null&&!_failed)ValueListenableBuilder<VideoPlayerValue>(
        valueListenable:c,builder:(context,v,_) {
          final size=v.size;
          final duration=v.duration.inMilliseconds;
          final max=duration>0?duration.toDouble():1.0;
          final slider=(_scrub??v.position.inMilliseconds.toDouble()).clamp(0.0,max).toDouble();
          return Stack(fit:StackFit.expand,children:[
            GestureDetector(behavior:HitTestBehavior.opaque,onTap:_toggleControls,
              onDoubleTapDown:(details)=>_tapX=details.localPosition.dx,
              onDoubleTap:()=>_seek(v.position+Duration(seconds:(_tapX??0)<MediaQuery.sizeOf(context).width/2?-10:10)),
              child:ClipRect(child:LayoutBuilder(builder:(context,constraints){
                if(size.width<=0||size.height<=0)return const SizedBox.shrink();
                final x=constraints.maxWidth/size.width,y=constraints.maxHeight/size.height;
                final scale=_zoom?math.max(x,y):math.min(x,y);
                final width=size.width*scale,height=size.height*scale;
                return OverflowBox(minWidth:width,maxWidth:width,minHeight:height,maxHeight:height,
                  child:c.surface());
              }))),
            if(v.isBuffering)const IgnorePointer(child:Center(child:CircularProgressIndicator(color:CinemaColors.accent))),
            if(_controls)Center(child:Row(mainAxisSize:MainAxisSize.min,children:[
              _button('Back 10 seconds',Icons.replay_10,()=>_seek(v.position-const Duration(seconds:10))),
              const SizedBox(width:12),
              IconButton.filled(style:IconButton.styleFrom(backgroundColor:Colors.black54,foregroundColor:Colors.white),
                tooltip:v.isPlaying?'Pause':'Play',iconSize:36,
                onPressed:()=>unawaited(_action(v.isPlaying?c.pause:c.play)),
                icon:Icon(v.isPlaying?Icons.pause:Icons.play_arrow)),
              const SizedBox(width:12),
              _button('Forward 10 seconds',Icons.forward_10,()=>_seek(v.position+const Duration(seconds:10))),
            ])),
            if(_controls)Positioned(top:0,left:0,right:0,child:Container(
              decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
                colors:[Colors.black87,Colors.transparent])),
              child:SafeArea(bottom:false,child:Row(children:[
                _button('Back',Icons.arrow_back,()=>Navigator.of(context).pop()),
                Expanded(child:Text(widget.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w600))),
                Padding(padding:const EdgeInsets.only(right:12),child:Text(size.height>0?'OFFLINE · ${size.height.round()}p':'OFFLINE',
                  style:const TextStyle(color:CinemaColors.accent,fontSize:12))),
              ])))),
            if(_controls)Positioned(bottom:0,left:0,right:0,child:Container(
              decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.bottomCenter,end:Alignment.topCenter,
                colors:[Colors.black87,Colors.transparent])),
              child:SafeArea(top:false,child:Column(mainAxisSize:MainAxisSize.min,children:[
                Slider(value:slider,max:max,activeColor:CinemaColors.accent,
                  onChangeStart:duration>0?(n){_hide?.cancel();setState(()=>_scrub=n);}:null,
                  onChanged:duration>0?(n)=>setState(()=>_scrub=n):null,
                  onChangeEnd:duration>0?(n){setState(()=>_scrub=null);_seek(Duration(milliseconds:n.round()));}:null),
                Row(children:[
                  const SizedBox(width:12),
                  Expanded(child:Text('${_time(Duration(milliseconds:slider.round()))} / ${_time(v.duration)}',
                    style:const TextStyle(color:Colors.white,fontSize:12),overflow:TextOverflow.ellipsis)),
                  if(c is NativeCinemaDecoder)_button('Subtitles',Icons.closed_caption_outlined,()=>unawaited(_subtitles())),
                  if(c.isAudioTrackSupportAvailable())_button('Audio tracks',Icons.audiotrack,()=>unawaited(_audio())),
                  _button(_zoom?'Fit video':'Zoom to fill',_zoom?Icons.fit_screen:Icons.aspect_ratio,(){
                    setState(()=>_zoom=!_zoom);_showControls();
                  }),
                  _button(_fullscreen?'Exit fullscreen':'Fullscreen',_fullscreen?Icons.fullscreen_exit:Icons.fullscreen,(){
                    setState(()=>_fullscreen=!_fullscreen);_display(_fullscreen);_showControls();
                  }),
                ]),
              ])))),
          ]);
        }),
      if(!_ready||_failed)OfflinePlayerLoading(failed:_failed,
        caption:_failed?'Unable to play this file on this device.':'Opening downloaded video…'),
      if(!_ready||_failed)Positioned(top:0,left:0,child:SafeArea(child:_button('Back',Icons.arrow_back,()=>Navigator.of(context).pop()))),
    ]));
  }
}

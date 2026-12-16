import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'local_audio_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'music_queue.dart';
import 'music_playback_provider.dart';
import 'youtube_music_player.dart';

typedef MusicTrackAction=Future<bool> Function(MusicTrack track);
typedef MusicPositionAction=Future<void> Function(MusicTrack track,Duration position,Duration duration);
class MusicPlayerAction {
  final String action;
  final MusicTrack track;
  const MusicPlayerAction(this.action,this.track);
}
const _accent=Color(0xffff9b53);
const _base=Color(0xff121212);
const _muted=Color(0xffb8b3b9);
const _tones=[Color(0xff44354d),Color(0xff22374a),Color(0xff29423c),Color(0xff54392e),Color(0xff34345a),Color(0xff4c3042)];
Color _tone(MusicTrack track)=>_tones[track.id.codeUnits.fold<int>(0,(a,b)=>a+b)%_tones.length];

class MusicTrackArtwork extends StatelessWidget{
  final MusicTrack track;
  final double size;
  const MusicTrackArtwork({super.key,required this.track,this.size=48});
  @override Widget build(BuildContext context)=>ClipRRect(
    borderRadius:BorderRadius.circular(5),
    child:SizedBox.square(dimension:size,child:Stack(fit:StackFit.expand,children:[
      CustomPaint(painter:_ArtworkPainter(_tone(track))),
      Image.network(track.thumbnail,fit:BoxFit.cover,errorBuilder:(_,_,_)=>const SizedBox.shrink()),
    ])),
  );
}
class _ArtworkPainter extends CustomPainter{
  final Color tone;
  const _ArtworkPainter(this.tone);
  @override void paint(Canvas c,Size s){
    c.drawRect(Offset.zero&s,Paint()..shader=LinearGradient(colors:[tone,_base],begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(Offset.zero&s));
    c.drawCircle(Offset(s.width*.64,s.height*.35),s.width*.23,Paint()..color=const Color(0xffe49a9b));
    final p=Path()..moveTo(0,s.height*.82)..lineTo(s.width*.31,s.height*.39)..lineTo(s.width*.53,s.height*.66)..lineTo(s.width*.72,s.height*.34)..lineTo(s.width,s.height*.88)..lineTo(s.width,s.height)..lineTo(0,s.height)..close();
    c.drawPath(p,Paint()..color=const Color(0xffa55ead));
  }
  @override bool shouldRepaint(_ArtworkPainter oldDelegate)=>tone!=oldDelegate.tone;
}

/// Route-scoped playback keeps the official embed visible. Leaving this route stops it.
class MusicNowPlayingPage extends StatelessWidget {
  final MusicQueue queue;
  final String origin;
  final MusicTrackAction? onSave,onOpened;
  final MusicPositionAction? onPosition;
  final bool startImmediately;
  final MusicPlayerFactory? playerFactory;
  const MusicNowPlayingPage({super.key,required this.queue,required this.origin,this.onSave,this.onOpened,this.onPosition,this.startImmediately=true,this.playerFactory});
  @override Widget build(BuildContext context)=>Theme(
    data:ThemeData(brightness:Brightness.dark,useMaterial3:true,fontFamily:'Poppins').copyWith(
      scaffoldBackgroundColor:_base,
      colorScheme:const ColorScheme.dark(primary:_accent,surface:_base),
      appBarTheme:const AppBarTheme(backgroundColor:Colors.transparent,foregroundColor:Colors.white),
      dividerColor:const Color(0xff363136),
    ),
    child:ProviderScope(
      overrides:[musicPlayerFactoryProvider.overrideWithValue(playerFactory??()=>IframeMusicPlayer(origin))],
      child:_MusicPlayerPage(queue:queue,onSave:onSave,onOpened:onOpened,onPosition:onPosition,startImmediately:startImmediately),
    ),
  );
}

class _MusicPlayerPage extends ConsumerStatefulWidget {
  final MusicQueue queue;
  final MusicTrackAction? onSave,onOpened;
  final MusicPositionAction? onPosition;
  final bool startImmediately;
  const _MusicPlayerPage({required this.queue,this.onSave,this.onOpened,this.onPosition,required this.startImmediately});
  @override ConsumerState<_MusicPlayerPage> createState()=>_MusicPlayerPageState();
}

class _MusicPlayerPageState extends ConsumerState<_MusicPlayerPage> with WidgetsBindingObserver {
  late final MusicPlaybackSession session;
  bool queueVisible=false,_videoRequested=false,_openingLocal=false,_initialStartPending=false,_starting=false;
  Animation<double>? _entryAnimation;
  String? _lastId;
  final _saved=<String>{};
  double? _drag;
  @override void initState(){
    super.initState();
    session=ref.read(musicPlaybackProvider(widget.queue));
    session.addListener(_trackChanged);
    WidgetsBinding.instance.addObserver(this);
    _initialStartPending=widget.startImmediately;
    if(!widget.startImmediately)session.preview(session.index);
    _lastId=session.track.id;
  }
  @override void didChangeDependencies(){
    super.didChangeDependencies();
    if(!_initialStartPending)return;
    final animation=ModalRoute.of(context)?.animation;
    if(animation!=_entryAnimation){
      _entryAnimation?.removeStatusListener(_entryStatus);
      _entryAnimation=animation;
      _entryAnimation?.addStatusListener(_entryStatus);
    }
    if(animation==null||animation.status==AnimationStatus.completed)_scheduleInitialStart();
  }
  void _entryStatus(AnimationStatus status){
    if(status==AnimationStatus.completed)_scheduleInitialStart();
  }
  void _scheduleInitialStart(){
    if(!_initialStartPending)return;
    _initialStartPending=false;
    _entryAnimation?.removeStatusListener(_entryStatus);
    _entryAnimation=null;
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!mounted||ModalRoute.of(context)?.isCurrent==false||WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed||_videoRequested)return;
      final cb=widget.onOpened;
      if(cb!=null)unawaited(cb(session.track).catchError((Object _)=>false));
      unawaited(_select(session.index));
    });
  }
  void _trackChanged(){
    final track=session.track;
    if(track.id==_lastId)return;
    _lastId=track.id;_drag=null;
    final cb=widget.onOpened;
    if(cb!=null)unawaited(cb(track).catchError((Object _)=>false));
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state!=AppLifecycleState.resumed&&_videoRequested)session.suspend();
  }
  @override void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    _entryAnimation?.removeStatusListener(_entryStatus);
    session.removeListener(_trackChanged);
    final report=widget.onPosition;
    if(report!=null)unawaited(report(session.track,session.position,session.duration).catchError((Object _){}));
    session.suspend(notify:false);
    super.dispose();
  }
  String _time(Duration d)=>'${d.inMinutes}:${(d.inSeconds%60).toString().padLeft(2,'0')}';
  String _label(MusicPhase phase)=>switch(phase){
    MusicPhase.loading=>'Loading YouTube…',MusicPhase.ready=>'Ready · tap play',
    MusicPhase.playing=>'Playing',MusicPhase.paused=>'Paused',MusicPhase.buffering=>'Buffering…',
    MusicPhase.ended=>'Finished',MusicPhase.error=>'Unavailable',MusicPhase.suspended=>'Playback stopped',
  };
  String _channel(MusicTrack t)=>t.channel.isEmpty?'YouTube':t.channel;
  Future<void> _save()async{
    final cb=widget.onSave,track=session.track;
    if(cb==null)return;
    try{
      final ok=await cb(track);
      if(!mounted)return;
      if(ok)setState(()=>_saved.add(track.id));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(ok?'Added to Liked Songs':'Could not save track.')));
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save track.')));
    }
  }
  Widget _row(MusicTrack track,{Widget? trailing,VoidCallback? onTap,Color? color})=>ListTile(
    contentPadding:EdgeInsets.zero,
    leading:MusicTrackArtwork(track:track),
    title:Text(track.label,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontWeight:FontWeight.w600,color:color,fontSize:14)),
    subtitle:Text(_channel(track),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,color:_muted)),
    trailing:trailing,onTap:onTap,
  );
  Widget _queuePanel(BuildContext sheetContext){
    final tracks=session.tracks,upcoming=tracks.skip(session.index+1).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        const Expanded(child:Text('Queue',style:TextStyle(fontSize:22,fontWeight:FontWeight.w800))),
        TextButton(onPressed:()=>Navigator.pop(sheetContext),child:const Text('Done')),
      ]),
      Text('Playing ${widget.queue.source}',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14,color:_muted)),
      const SizedBox(height:12),
      _row(session.track,color:_accent,trailing:IconButton.filled(style:IconButton.styleFrom(backgroundColor:Colors.white,foregroundColor:_base),tooltip:'Play current track',onPressed:()=>Navigator.pop(sheetContext,-1),icon:const Icon(Icons.play_arrow))),
      const SizedBox(height:16),
      Row(children:[
        Expanded(child:Text('Next from ${widget.queue.source}',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w700))),
        TextButton(onPressed:upcoming.isEmpty?null:session.clearUpcoming,child:const Text('Clear')),
      ]),
      if(upcoming.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:20),child:Text('No upcoming tracks',style:TextStyle(color:_muted))),
      Expanded(child:ReorderableListView.builder(
        buildDefaultDragHandles:false,itemCount:upcoming.length,
        onReorder:session.reorderUpcoming,
        itemBuilder:(context,i){
          final t=upcoming[i];
          return KeyedSubtree(key:ValueKey(t.id),child:_row(t,onTap:()=>Navigator.pop(sheetContext,session.index+1+i),trailing:Row(mainAxisSize:MainAxisSize.min,children:[
            IconButton(tooltip:'Remove from queue',onPressed:()=>session.removeUpcoming(i),icon:const Icon(Icons.close,size:18,color:_muted)),
            ReorderableDragStartListener(index:i,child:const SizedBox(width:40,height:48,child:Icon(Icons.drag_handle,color:_muted))),
          ])));
        },
      )),
      const SizedBox(height:8),
      Row(children:[
        Expanded(child:_queueToggle('Shuffle',Icons.shuffle,session.shuffle,session.toggleShuffle)),
        const SizedBox(width:10),
        Expanded(child:_queueToggle('Repeat',session.repeat?Icons.repeat_one:Icons.repeat,session.repeat,session.toggleRepeat)),
      ]),
    ]);
  }
  Widget _queueToggle(String label,IconData icon,bool active,VoidCallback action)=>FilledButton(
    style:FilledButton.styleFrom(backgroundColor:const Color(0xff2b2b2b),foregroundColor:active?_accent:Colors.white,padding:const EdgeInsets.symmetric(vertical:12),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),
    onPressed:action,child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(icon,size:26),const SizedBox(height:5),Text(label)]));
  Future<void> _showQueue()async{
    if(queueVisible)return;
    queueVisible=true;
    // The official video must not play beneath a covering sheet.
    if(_videoRequested)session.suspend();
    try{
      final selected=await showModalBottomSheet<int>(context:context,isScrollControlled:true,useSafeArea:true,
        backgroundColor:const Color(0xff202020),showDragHandle:true,
        builder:(sheetContext)=>FractionallySizedBox(heightFactor:.88,child:SafeArea(top:false,
          child:Padding(padding:const EdgeInsets.fromLTRB(16,0,16,12),child:ListenableBuilder(listenable:session,builder:(context,_)=>_queuePanel(sheetContext))))));
      if(!mounted||selected==null)return;
      if(selected==-1){await _play();}
      else{await _select(selected);}
    }finally{queueVisible=false;}
  }
  Future<void> _share()async{
    if(_videoRequested)session.suspend();
    try{await const MethodChannel('gg.isme/music_addon').invokeMethod<void>('shareTrack',{'id':session.track.id});}
    catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Sharing unavailable.')));}
  }
  Future<void> _showOptions()async{
    if(_videoRequested)session.suspend();
    final track=session.track;
    final choice=await showModalBottomSheet<String>(context:context,isScrollControlled:true,useSafeArea:true,
      backgroundColor:const Color(0xff202020),showDragHandle:true,
      builder:(sheetContext)=>SafeArea(top:false,child:SingleChildScrollView(child:Padding(padding:const EdgeInsets.fromLTRB(16,0,16,16),child:Column(mainAxisSize:MainAxisSize.min,children:[
        _row(track),const Divider(color:Color(0xff353535)),
        for(final option in <(String,IconData,String)>[
          ('share',Icons.ios_share,'Share link'),('save',Icons.favorite_outline,'Add to Liked Songs'),
          ('playlist',Icons.add_circle_outline,'Add to playlist'),('queue',Icons.queue_music,'View queue'),
          if(track.channel.isNotEmpty)('artist',Icons.person_outline,'Go to artist / channel'),
          ('release',Icons.album_outlined,'Go to release'),('local',Icons.headphones_outlined,'Local audio'),
        ])ListTile(contentPadding:EdgeInsets.zero,leading:Icon(option.$2,color:_muted,size:26),title:Text(option.$3),onTap:()=>Navigator.pop(sheetContext,option.$1)),
      ])))));
    if(!mounted||choice==null)return;
    if(choice=='share'){await _share();}
    else if(choice=='save'){await _save();}
    else if(choice=='queue'){await _showQueue();}
    else if(choice=='local'){await _localAudio();}
    else{Navigator.of(context).pop(MusicPlayerAction(choice,track));}
  }
  bool get _canStart=>mounted&&ModalRoute.of(context)?.isCurrent!=false&&WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
  Future<void> _play()async{
    if(_starting||!_canStart)return;
    if(!_videoRequested||session.phase==MusicPhase.suspended||session.phase==MusicPhase.error){
      await _select(session.index);
    }else{await session.toggle();}
  }
  Future<void> _select(int index)async{
    if(!_canStart||_starting||index<0||index>=session.tracks.length)return;
    _initialStartPending=false;
    _starting=true;
    try{
      if(!_videoRequested){
        setState(()=>_videoRequested=true);
        await WidgetsBinding.instance.endOfFrame;
      }
      if(!_canStart)return;
      if(session.phase==MusicPhase.suspended){
        await session.resume(at:index,autoplay:true);
      }else{
        await session.select(index,autoplay:true);
      }
    }finally{_starting=false;}
  }
  Future<void> _localAudio()async{
    if(_openingLocal)return;
    _openingLocal=true;
    if(_videoRequested)session.suspend();
    try{
      final theme=Theme.of(context);
      await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Theme(data:theme,child:const MusicLocalAudioPage())));
    }finally{_openingLocal=false;}
  }
  Widget _poster(MusicTrack track,double size)=>SizedBox.square(dimension:size,child:AnimatedSwitcher(
    duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:240),
    child:ClipRRect(key:ValueKey(track.id),borderRadius:BorderRadius.circular(8),child:Stack(fit:StackFit.expand,children:[
      CustomPaint(painter:_ArtworkPainter(_tone(track))),
      Image.network(track.thumbnail,fit:BoxFit.cover,errorBuilder:(_,_,_)=>const SizedBox.shrink()),
    ])),
  ));
  Widget _controls(){
    final track=session.track,duration=session.duration.inMilliseconds;
    final position=session.position.inMilliseconds.clamp(0,math.max(0,duration));
    final value=(_drag??position.toDouble()).clamp(0.0,math.max(1,duration).toDouble()).toDouble();
    final playing=session.phase==MusicPhase.playing;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          AnimatedSwitcher(duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:180),
            layoutBuilder:(current,previous)=>Stack(alignment:Alignment.centerLeft,children:[...previous,if(current!=null)current]),
            child:Column(key:ValueKey(track.id),crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(track.label,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:23,fontWeight:FontWeight.w700,height:1.15,letterSpacing:-.4)),
              const SizedBox(height:5),Text(_channel(track),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,fontSize:14)),
            ])),
        ])),
        if(widget.onSave!=null)IconButton(tooltip:'Add to Liked Songs',onPressed:_saved.contains(track.id)?null:_save,icon:Icon(_saved.contains(track.id)?Icons.check_circle:Icons.add_circle_outline,size:32,color:_saved.contains(track.id)?_accent:Colors.white)),
      ]),
      if(_videoRequested&&(session.phase==MusicPhase.error||session.phase==MusicPhase.suspended))...[
        const SizedBox(height:8),
        Text(session.error??'Playback stopped',style:TextStyle(fontSize:12,color:session.error==null?_muted:Colors.orangeAccent)),
        OutlinedButton(onPressed:()=>unawaited(_play()),child:Text(session.phase==MusicPhase.suspended?'Resume player':'Retry')),
      ]else if(_videoRequested&&(session.phase==MusicPhase.loading||session.phase==MusicPhase.buffering))...[
        const SizedBox(height:8),Text(_label(session.phase),style:const TextStyle(color:_muted,fontSize:12)),
      ],
      const SizedBox(height:12),
      SliderTheme(data:SliderTheme.of(context).copyWith(trackHeight:3,thumbShape:const RoundSliderThumbShape(enabledThumbRadius:6),
        activeTrackColor:Colors.white,inactiveTrackColor:Colors.white30,thumbColor:Colors.white,overlayColor:Colors.white12),
        child:Slider(value:value,max:math.max(1,duration).toDouble(),
          onChanged:session.canControl&&duration>0?(v)=>setState(()=>_drag=v):null,
          onChangeEnd:session.canControl&&duration>0?(v){setState(()=>_drag=null);unawaited(session.seek(Duration(milliseconds:v.round())));}:null)),
      Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
        Text(_time(Duration(milliseconds:value.round())),style:const TextStyle(color:_muted,fontSize:11)),
        Text('-${_time(Duration(milliseconds:math.max(0,duration-value.round())))}',style:const TextStyle(color:_muted,fontSize:11)),
      ]),
      const SizedBox(height:14),
      Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
        IconButton(tooltip:'Shuffle upcoming tracks',onPressed:session.toggleShuffle,icon:Icon(Icons.shuffle,color:session.shuffle?_accent:Colors.white)),
        IconButton(tooltip:'Previous track',onPressed:session.canPrevious?()=>unawaited(_select(session.index-1)):null,icon:const Icon(Icons.skip_previous,size:32)),
        SizedBox.square(dimension:70,child:IconButton.filled(style:IconButton.styleFrom(backgroundColor:Colors.white,foregroundColor:_base,disabledBackgroundColor:Colors.white38),
          tooltip:playing?'Pause':'Play video',onPressed:(!_videoRequested||session.canControl||session.phase==MusicPhase.suspended||session.phase==MusicPhase.error)?()=>unawaited(_play()):null,
          icon:AnimatedSwitcher(duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:140),
            transitionBuilder:(child,animation)=>ScaleTransition(scale:animation,child:child),
            child:Icon(playing?Icons.pause:Icons.play_arrow,key:ValueKey(playing),size:36)))),
        IconButton(tooltip:'Next track',onPressed:session.canNext?()=>unawaited(_select(session.index+1)):null,icon:const Icon(Icons.skip_next,size:32)),
        IconButton(tooltip:'Repeat current track',onPressed:session.toggleRepeat,icon:Icon(session.repeat?Icons.repeat_one:Icons.repeat,color:session.repeat?_accent:Colors.white)),
      ]),
      const SizedBox(height:14),
      Row(children:[
        const Expanded(child:Text('YouTube',style:TextStyle(fontSize:12,color:_muted))),
        TextButton.icon(onPressed:()=>unawaited(_localAudio()),icon:const Icon(Icons.headphones_outlined,size:18),label:const Text('Local audio',style:TextStyle(fontSize:12))),
        IconButton(tooltip:'Share track',onPressed:()=>unawaited(_share()),icon:const Icon(Icons.ios_share)),
        IconButton(tooltip:'Open queue',onPressed:()=>unawaited(_showQueue()),icon:const Icon(Icons.queue_music)),
      ]),
    ]);
  }
  @override Widget build(BuildContext context){
    ref.watch(musicPlaybackProvider(widget.queue));
    if(_videoRequested&&ModalRoute.of(context)?.isCurrent==false){
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)session.suspend();});
    }
    return ListenableBuilder(listenable:session,builder:(context,_){
      final player=session.player;
      final showPlayer=_videoRequested&&player is IframeMusicPlayer&&session.phase!=MusicPhase.suspended;
      return Scaffold(
        body:AnimatedContainer(duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:320),
          curve:Curves.easeOutCubic,decoration:BoxDecoration(gradient:LinearGradient(
          colors:[_tone(session.track),_base],begin:Alignment.topCenter,end:Alignment.bottomCenter)),
          child:SafeArea(child:LayoutBuilder(builder:(context,box){
            if(box.maxWidth<200||box.maxHeight<260){
              WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)session.suspend();});
              return const Center(child:Text('Expand the window to play YouTube.'));
            }
            final embedHeight=math.max(200.0,math.min((box.maxWidth-48)*9/16,box.maxHeight*.42));
            final posterSize=math.max(112.0,math.min(box.maxWidth-48,box.maxHeight*.49));
            return Column(children:[
              Padding(padding:const EdgeInsets.symmetric(horizontal:8),child:Row(children:[
                IconButton(tooltip:'Back',onPressed:(){session.suspend();Navigator.of(context).pop();},icon:const Icon(Icons.keyboard_arrow_down,size:30)),
                Expanded(child:Column(children:[
                  const Text('PLAYING FROM',style:TextStyle(color:_muted,fontSize:10,letterSpacing:1.3)),
                  Text(widget.queue.source,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w700)),
                ])),
                IconButton(tooltip:'Track options',onPressed:()=>unawaited(_showOptions()),icon:const Icon(Icons.more_horiz)),
              ])),
              if(showPlayer)
                Padding(padding:const EdgeInsets.fromLTRB(24,12,24,0),child:ClipRRect(borderRadius:BorderRadius.circular(6),
                  child:SizedBox(height:embedHeight,width:double.infinity,child:WebViewWidget(key:ObjectKey(player),controller:player.controller.webViewController))))
              else
                Padding(padding:const EdgeInsets.only(top:12),child:Center(child:_poster(session.track,posterSize))),
              Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(24,22,24,16),children:[_controls()])),
            ]);
          })),
        ),
      );
    });
  }
}

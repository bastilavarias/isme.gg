import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'music_queue.dart';
import 'native_music_controller.dart';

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
const _tones=[Color(0xff174779),Color(0xff29423c),Color(0xff54392e),Color(0xff34345a),Color(0xff4c3042),Color(0xff44354d)];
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

/// A poster-only view of the shared native audio session. The route never owns
/// a video player, a WebView or a background lifecycle suspension.
class MusicNowPlayingPage extends StatefulWidget {
  final MusicQueue queue;
  final MusicTrackAction? onSave,onOpened,onIsSaved;
  final MusicPositionAction? onPosition;
  final bool startImmediately;
  final NativeMusicController? controller;
  const MusicNowPlayingPage({super.key,required this.queue,this.onSave,this.onOpened,this.onIsSaved,this.onPosition,this.startImmediately=true,this.controller});
  @override State<MusicNowPlayingPage> createState()=>_MusicNowPlayingPageState();
}
class _MusicNowPlayingPageState extends State<MusicNowPlayingPage>{
  late final NativeMusicController controller=widget.controller??NativeMusicController.instance;
  bool _queueOpen=false;
  final _saved=<String>{};
  bool _saving=false;
  int _savedGeneration=0;
  String? _lastId;
  double? _drag;
  @override void initState(){
    super.initState();
    controller.addListener(_changed);
    controller.observe();
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!mounted)return;
      unawaited(_refreshSaved());
      if(widget.startImmediately)unawaited(controller.start(widget.queue));
    });
  }
  MusicTrack get _track=>controller.state.track??widget.queue.tracks[widget.queue.selected];
  void _changed(){
    if(!mounted)return;
    final t=controller.state.track;
    if(t!=null&&t.id!=_lastId){
      _lastId=t.id;_drag=null;
      unawaited(_refreshSaved());
      final cb=widget.onOpened;
      if(cb!=null)unawaited(cb(t).catchError((Object _)=>false));
    }
    setState((){});
  }
  @override void dispose(){
    controller.removeListener(_changed);
    final state=controller.state,report=widget.onPosition;
    if(report!=null)unawaited(report(_track,Duration(milliseconds:state.position),Duration(milliseconds:state.duration)).catchError((Object _){}));
    // Music continues with the service when the route is minimized or the screen locks.
    super.dispose();
  }
  String _time(int ms){final s=math.max(0,ms)~/1000;return '${s~/60}:${(s%60).toString().padLeft(2,'0')}';}
  String _channel(MusicTrack t)=>t.channel.isEmpty?'YouTube':t.channel;
  Future<void> _refreshSaved()async{
    final cb=widget.onIsSaved,track=_track;if(cb==null)return;
    final generation=++_savedGeneration;
    try{
      final saved=await cb(track);
      if(mounted&&generation==_savedGeneration)setState(()=>saved?_saved.add(track.id):_saved.remove(track.id));
    }catch(_){}
  }
  Future<void> _save()async{
    final cb=widget.onSave,track=_track;if(cb==null||_saving)return;
    setState(()=>_saving=true);
    try{
      final ok=await cb(track);
      if(!mounted)return;
      if(ok){
        if(widget.onIsSaved!=null){await _refreshSaved();}
        else{setState(()=>_saved.add(track.id));}
      }else{ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save library changes.')));}
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save library changes.')));}
    finally{if(mounted)setState(()=>_saving=false);}
  }
  Future<void> _share()async{
    try{await const MethodChannel('gg.isme/music_addon').invokeMethod<void>('shareTrack',{'id':_track.id});}
    catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Sharing unavailable.')));}
  }
  void _command(String action,{int value=0,int other=0})=>unawaited(controller.command(action,value:value,other:other));
  void _play(){
    final state=controller.state;
    if(state.track==null){unawaited(controller.start(widget.queue));return;}
    _command(state.phase=='error'?'retry':'toggle');
  }
  Widget _row(MusicTrack t,{Widget? trailing,VoidCallback? onTap,Color? color})=>ListTile(
    contentPadding:EdgeInsets.zero,leading:MusicTrackArtwork(track:t),
    title:Text(t.label,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:color,fontSize:14,fontWeight:FontWeight.w600)),
    subtitle:Text(_channel(t),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,fontSize:12)),
    trailing:trailing,onTap:onTap);
  Future<void> _queue()async{
    if(_queueOpen)return;_queueOpen=true;
    try{await showModalBottomSheet<void>(context:context,isScrollControlled:true,useSafeArea:true,showDragHandle:true,
      backgroundColor:const Color(0xff202020),builder:(sheetContext)=>FractionallySizedBox(heightFactor:.88,
        child:SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(16,0,16,12),
          child:ListenableBuilder(listenable:controller,builder:(context,_){
            final state=controller.state;
            final items=state.tracks.isEmpty?widget.queue.tracks:state.tracks;
            final current=state.tracks.isEmpty?widget.queue.selected:state.index;
            final source=state.tracks.isEmpty?widget.queue.source:state.source;
            final upcoming=items.skip(current+1).toList();
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Row(children:[const Expanded(child:Text('Queue',style:TextStyle(fontSize:23,fontWeight:FontWeight.w800))),
                TextButton(onPressed:()=>Navigator.pop(sheetContext),child:const Text('Done'))]),
              Text('Playing $source',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted)),
              const SizedBox(height:12),
              _row(items[current],color:_accent,trailing:IconButton.filled(style:IconButton.styleFrom(backgroundColor:Colors.white,foregroundColor:_base),
                tooltip:'Play current track',onPressed:_play,icon:Icon(state.playing?Icons.pause:Icons.play_arrow))),
              const SizedBox(height:12),
              Row(children:[Expanded(child:Text('Next from $source',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700))),
                TextButton(onPressed:upcoming.isEmpty?null:()=>_command('clear'),child:const Text('Clear'))]),
              Expanded(child:upcoming.isEmpty?const Center(child:Text('No upcoming tracks',style:TextStyle(color:_muted))):
                ReorderableListView.builder(buildDefaultDragHandles:false,itemCount:upcoming.length,
                  onReorder:(from,to){if(to>from)to--;_command('reorder',value:current+1+from,other:current+1+to);},
                  itemBuilder:(context,i){final t=upcoming[i];return KeyedSubtree(key:ValueKey(t.id),
                    child:_row(t,onTap:()=>_command('select',value:current+1+i),trailing:Row(mainAxisSize:MainAxisSize.min,children:[
                      IconButton(tooltip:'Remove from queue',onPressed:()=>_command('remove',value:current+1+i),icon:const Icon(Icons.close,size:18,color:_muted)),
                      ReorderableDragStartListener(index:i,child:const SizedBox(width:40,height:48,child:Icon(Icons.drag_handle,color:_muted))),
                    ])));})),
              const SizedBox(height:10),
              Row(children:[Expanded(child:_queueButton('Shuffle',Icons.shuffle,state.shuffle,()=>_command('shuffle'))),
                const SizedBox(width:10),Expanded(child:_queueButton('Repeat',state.repeat?Icons.repeat_one:Icons.repeat,state.repeat,()=>_command('repeat')))]),
            ]);
          })))));}
    finally{_queueOpen=false;}
  }
  Widget _queueButton(String label,IconData icon,bool active,VoidCallback action)=>FilledButton(
    style:FilledButton.styleFrom(backgroundColor:const Color(0xff2b2b2b),foregroundColor:active?_accent:Colors.white,
      padding:const EdgeInsets.symmetric(vertical:12),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),
    onPressed:action,child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(icon,size:25),const SizedBox(height:5),Text(label)]));
  Future<void> _options()async{
    final t=_track;
    final choice=await showModalBottomSheet<String>(context:context,isScrollControlled:true,useSafeArea:true,showDragHandle:true,
      backgroundColor:const Color(0xff202020),builder:(sheetContext)=>SafeArea(top:false,child:SingleChildScrollView(
        padding:const EdgeInsets.fromLTRB(16,0,16,16),child:Column(mainAxisSize:MainAxisSize.min,children:[
          _row(t),const Divider(color:Color(0xff353535)),
          for(final option in <(String,IconData,String)>[
            ('share',Icons.ios_share,'Share link'),('save',_saved.contains(t.id)?Icons.favorite:Icons.favorite_outline,_saved.contains(t.id)?'Remove from Liked Songs':'Add to Liked Songs'),
            ('playlist',Icons.add_circle_outline,'Add to playlist'),('queue',Icons.queue_music,'View queue'),
            if(t.channel.isNotEmpty)('artist',Icons.person_outline,'Go to artist / channel'),
            ('release',Icons.album_outlined,'Go to release'),('stop',Icons.stop_circle_outlined,'Stop playback'),
          ])ListTile(contentPadding:EdgeInsets.zero,leading:Icon(option.$2,color:_muted,size:25),
            title:Text(option.$3),onTap:()=>Navigator.pop(sheetContext,option.$1)),
        ]))));
    if(!mounted||choice==null)return;
    switch(choice){
      case 'share':await _share();break;
      case 'save':await _save();break;
      case 'queue':await _queue();break;
      case 'stop':await controller.command('stop');if(mounted)Navigator.pop(context);break;
      default:Navigator.pop(context,MusicPlayerAction(choice,t));
    }
  }
  Widget _poster(MusicTrack t,double size)=>SizedBox.square(key:const ValueKey('music-square-artwork'),dimension:size,child:AnimatedSwitcher(
    duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:200),
    child:ClipRRect(key:ValueKey(t.id),borderRadius:BorderRadius.circular(8),
      child:Stack(fit:StackFit.expand,children:[
        CustomPaint(painter:_ArtworkPainter(_tone(t))),
        Image.network(t.thumbnail,fit:BoxFit.cover,errorBuilder:(_,_,_)=>const SizedBox.shrink()),
      ])),
  ));
  Widget _transport(NativeMusicState state){
    final ready=const ['playing','paused','ended'].contains(state.phase);
    final duration=math.max(0,state.duration),at=(_drag??state.position.toDouble()).clamp(0.0,math.max(1,duration).toDouble()).toDouble();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(_track.label,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:23,fontWeight:FontWeight.w700,height:1.15,letterSpacing:-.35)),
        const SizedBox(height:7),Text(_channel(_track),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,fontSize:15)),
      ])),if(widget.onSave!=null)IconButton(tooltip:_saved.contains(_track.id)?'Remove from Liked Songs':'Add to Liked Songs',onPressed:_saving||(_saved.contains(_track.id)&&widget.onIsSaved==null)?null:_save,
        icon:Icon(_saved.contains(_track.id)?Icons.check_circle:Icons.add_circle_outline,size:31,color:_saved.contains(_track.id)?_accent:Colors.white))]),
      const SizedBox(height:16),
      SliderTheme(data:SliderTheme.of(context).copyWith(trackHeight:4,thumbShape:const RoundSliderThumbShape(enabledThumbRadius:6),
        activeTrackColor:Colors.white,inactiveTrackColor:Colors.white30,thumbColor:Colors.white,overlayColor:Colors.white12),
        child:Slider(value:at,max:math.max(1,duration).toDouble(),
          onChanged:ready&&duration>0?(v)=>setState(()=>_drag=v):null,
          onChangeEnd:ready&&duration>0?(v){setState(()=>_drag=null);_command('seek',value:v.round());}:null)),
      Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
        Text(_time(at.round()),style:const TextStyle(color:_muted,fontSize:12)),
        Text('-${_time(duration-at.round())}',style:const TextStyle(color:_muted,fontSize:12))]),
      const SizedBox(height:18),
      Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
        IconButton(tooltip:'Shuffle',onPressed:()=>_command('shuffle'),icon:Icon(Icons.shuffle,size:26,color:state.shuffle?_accent:Colors.white)),
        IconButton(tooltip:'Previous track',onPressed:state.index>0?()=>_command('previous'):null,icon:const Icon(Icons.skip_previous,size:33)),
        SizedBox.square(dimension:70,child:IconButton.filled(style:IconButton.styleFrom(backgroundColor:Colors.white,foregroundColor:_base),
          tooltip:state.playing?'Pause':state.phase=='error'?'Retry':'Play',
          onPressed:_play,icon:AnimatedSwitcher(duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:140),
            child:state.loading?const SizedBox(key:ValueKey('loading'),width:24,height:24,child:CircularProgressIndicator(strokeWidth:2,color:_base)):
            Icon(state.playing?Icons.pause:Icons.play_arrow,key:ValueKey(state.playing),size:36)))),
        IconButton(tooltip:'Next track',onPressed:state.index+1<state.tracks.length?()=>_command('next'):null,icon:const Icon(Icons.skip_next,size:33)),
        IconButton(tooltip:'Repeat',onPressed:()=>_command('repeat'),icon:Icon(state.repeat?Icons.repeat_one:Icons.repeat,size:26,color:state.repeat?_accent:Colors.white)),
      ]),
      const SizedBox(height:15),
      Row(children:[
        Expanded(child:Text(state.phase=='error'?state.error:state.loading?'Connecting…':'',maxLines:2,overflow:TextOverflow.ellipsis,
          style:TextStyle(fontSize:12,color:state.phase=='error'?Colors.orangeAccent:_muted))),
        IconButton(tooltip:'Share track',onPressed:_share,icon:const Icon(Icons.ios_share,size:26)),
        const SizedBox(width:8),IconButton(tooltip:'Open queue',onPressed:_queue,icon:const Icon(Icons.queue_music,size:28)),
      ]),
    ]);
  }
  @override Widget build(BuildContext context){
    final state=controller.state,t=_track;
    return Theme(data:ThemeData(brightness:Brightness.dark,useMaterial3:true,fontFamily:'Poppins').copyWith(
      scaffoldBackgroundColor:_base,colorScheme:const ColorScheme.dark(primary:_accent,surface:_base)),child:Scaffold(
      body:AnnotatedRegion<SystemUiOverlayStyle>(value:SystemUiOverlayStyle.light.copyWith(statusBarColor:Colors.transparent,
        systemNavigationBarColor:_base),child:AnimatedContainer(
        duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:250),
        decoration:BoxDecoration(gradient:LinearGradient(colors:[_tone(t),Color.lerp(_tone(t),_base,.55)!,_base],
          begin:Alignment.topCenter,end:Alignment.bottomCenter)),
        child:SafeArea(child:LayoutBuilder(builder:(context,box){
          final size=math.max(90.0,math.min(box.maxWidth-48,box.maxHeight*.47));
          return Column(children:[
            Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[
              IconButton(tooltip:'Minimize player',onPressed:()=>Navigator.maybePop(context),icon:const Icon(Icons.keyboard_arrow_down,size:32)),
              Expanded(child:Column(children:[
                const Text('PLAYING FROM',style:TextStyle(color:_muted,fontSize:11,letterSpacing:1.3)),
                Text(state.track==null?widget.queue.source:state.source,maxLines:1,overflow:TextOverflow.ellipsis,
                  style:const TextStyle(fontSize:14,fontWeight:FontWeight.w700))])),
              IconButton(tooltip:'Track options',onPressed:_options,icon:const Icon(Icons.more_horiz,size:25)),
            ])),
            Expanded(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(24,12,24,20),child:ConstrainedBox(
              constraints:BoxConstraints(minHeight:math.max(0,box.maxHeight-80)),
              child:Column(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
                Center(child:_poster(t,size)),const SizedBox(height:26),_transport(state),
              ])))),
          ]);
        })),
      ))));
  }
}

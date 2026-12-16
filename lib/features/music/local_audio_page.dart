import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Local audio has its own Android foreground media service. No remote URLs or
/// YouTube video IDs are accepted by this channel.
class MusicLocalAudioPage extends StatefulWidget {
  const MusicLocalAudioPage({super.key});
  @override State<MusicLocalAudioPage> createState()=>_MusicLocalAudioPageState();
}
class _MusicLocalAudioPageState extends State<MusicLocalAudioPage> {
  static const _channel=MethodChannel('gg.isme/local_music');
  Timer? _poll;
  Map<String,dynamic> _state={};
  bool _busy=false,_polling=false,_selected=false;
  String? _error;
  double? _drag;
  @override void initState(){
    super.initState();
    _poll=Timer.periodic(const Duration(milliseconds:500),(_)=>unawaited(_refresh()));
    unawaited(_refresh());
  }
  @override void dispose(){
    _poll?.cancel();
    unawaited(_channel.invokeMethod<void>('stop').catchError((Object _){}));
    super.dispose();
  }
  Future<void> _refresh()async{
    if(_polling)return;
    _polling=true;
    try{
      final value=await _channel.invokeMapMethod<String,dynamic>('state');
      if(mounted&&value!=null)setState(()=>_state=value);
    }catch(_){
      if(mounted)setState(()=>_error='Local audio is unavailable.');
    }finally{_polling=false;}
  }
  Future<void> _pick()async{
    if(_busy)return;
    setState((){_busy=true;_error=null;});
    try{
      final picked=await _channel.invokeMethod<bool>('pick');
      if(mounted&&picked==true)setState(()=>_selected=true);
    }catch(_){
      if(mounted)setState(()=>_error='Could not open this audio file.');
    }finally{
      if(mounted){setState(()=>_busy=false);unawaited(_refresh());}
    }
  }
  Future<void> _command(String name,{int? position})async{
    try{
      await _channel.invokeMethod<void>(name,position==null?null:{'position':position});
      if(mounted)unawaited(_refresh());
    }catch(_){
      if(mounted)setState(()=>_error='Playback command failed.');
    }
  }
  String _time(double ms){final s=(ms/1000).floor();return '${s~/60}:${(s%60).toString().padLeft(2,'0')}';}
  @override Widget build(BuildContext context){
    final phase=_state['phase'] as String? ??'stopped';
    final title=_state['title'] as String? ??'Choose your music';
    final duration=(_state['duration'] as num? ??0).toDouble();
    final position=(_state['position'] as num? ??0).toDouble();
    final value=(_drag??position).clamp(0.0,math.max(1.0,duration)).toDouble();
    final playing=phase=='playing',ready=const ['playing','paused','ended'].contains(phase);
    return Scaffold(backgroundColor:const Color(0xff121212),
      body:DecoratedBox(decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xff44354d),Color(0xff121212)],begin:Alignment.topCenter,end:Alignment.bottomCenter)),
        child:SafeArea(child:LayoutBuilder(builder:(context,box){
          final size=math.max(100.0,math.min(box.maxWidth-48,box.maxHeight*.49));
          return Column(children:[
            Row(children:[
              IconButton(tooltip:'Close audio player',onPressed:()=>Navigator.of(context).pop(),icon:const Icon(Icons.keyboard_arrow_down,size:30)),
              const Expanded(child:Center(child:Text('LOCAL AUDIO',style:TextStyle(fontSize:12,fontWeight:FontWeight.w700,letterSpacing:1.3)))),
              IconButton(tooltip:'Choose another audio file',onPressed:_busy?null:_pick,icon:const Icon(Icons.folder_open_outlined)),
            ]),
            Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(24,12,24,24),children:[
              Center(child:SizedBox.square(dimension:size,child:ClipRRect(borderRadius:BorderRadius.circular(8),
                child:CustomPaint(painter:_LocalCoverPainter())))),
              const SizedBox(height:24),
              Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:24,fontWeight:FontWeight.w700,height:1.15)),
              const SizedBox(height:6),
              const Text('On this device · Background playback',style:TextStyle(color:Colors.white60,fontSize:13)),
              const SizedBox(height:20),
              SliderTheme(data:SliderTheme.of(context).copyWith(trackHeight:3,thumbShape:const RoundSliderThumbShape(enabledThumbRadius:6),activeTrackColor:Colors.white,thumbColor:Colors.white),
                child:Slider(value:value,max:math.max(1.0,duration),onChanged:ready&&duration>0?(v)=>setState(()=>_drag=v):null,
                  onChangeEnd:ready&&duration>0?(v){setState(()=>_drag=null);unawaited(_command('seek',position:v.round()));}:null)),
              Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
                Text(_time(value),style:const TextStyle(fontSize:11,color:Colors.white60)),
                Text(_time(duration),style:const TextStyle(fontSize:11,color:Colors.white60)),
              ]),
              const SizedBox(height:16),
              Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                IconButton(tooltip:'Back 10 seconds',onPressed:ready?()=>unawaited(_command('seek',position:math.max(0,position.round()-10000))):null,icon:const Icon(Icons.replay_10,size:30)),
                const SizedBox(width:18),
                SizedBox.square(dimension:68,child:IconButton.filled(
                  tooltip:playing?'Pause':ready?'Play':'Choose audio file',
                  style:IconButton.styleFrom(backgroundColor:Colors.white,foregroundColor:const Color(0xff121212)),
                  onPressed:_busy||phase=='loading'?null:ready?()=>unawaited(_command(playing?'pause':'play')):_pick,
                  icon:AnimatedSwitcher(duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:160),
                    child:Icon(playing?Icons.pause:Icons.play_arrow,key:ValueKey(playing),size:36)))),
                const SizedBox(width:18),
                IconButton(tooltip:'Forward 10 seconds',onPressed:ready?()=>unawaited(_command('seek',position:position.round()+10000)):null,icon:const Icon(Icons.forward_10,size:30)),
              ]),
              const SizedBox(height:24),
              if(_error!=null||phase=='error')Text(_error??'This file could not be played. Choose an audio-only file.',style:const TextStyle(color:Colors.orangeAccent)),
              if(_busy||phase=='loading')const LinearProgressIndicator()
              else if(!_selected||phase=='stopped'||phase=='error')
                FilledButton.icon(onPressed:_pick,icon:const Icon(Icons.folder_open),label:const Text('Choose audio file')),
              if(ready)TextButton(onPressed:()=>unawaited(_command('stop')),child:const Text('Stop playback')),
              const Text('Audio continues when the screen locks or the app is minimized. Closing this player stops it.',textAlign:TextAlign.center,style:TextStyle(fontSize:12,color:Colors.white54)),
            ])),
          ]);
        })),
      ),
    );
  }
}

class _LocalCoverPainter extends CustomPainter{
  @override void paint(Canvas canvas,Size size){
    final rect=Offset.zero&size;
    canvas.drawRect(rect,Paint()..shader=const LinearGradient(colors:[Color(0xff422e51),Color(0xff201c31)],begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(rect));
    final center=Offset(size.width*.58,size.height*.42);
    final radius=size.width*.24;
    canvas.drawCircle(center,radius,Paint()..color=const Color(0xffe8aa9f));
    for(var i=1;i<=3;i++){canvas.drawCircle(center,radius+i*size.width*.055,Paint()..color=const Color(0x55e8aa9f)..style=PaintingStyle.stroke..strokeWidth=1.5);}
    final path=Path()..moveTo(0,size.height*.8)..lineTo(size.width*.28,size.height*.51)..lineTo(size.width*.50,size.height*.72)..lineTo(size.width*.74,size.height*.48)..lineTo(size.width,size.height*.79)..lineTo(size.width,size.height)..lineTo(0,size.height)..close();
    canvas.drawPath(path,Paint()..color=const Color(0xffa45ea6));
  }
  @override bool shouldRepaint(_LocalCoverPainter oldDelegate)=>false;
}

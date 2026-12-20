import 'dart:math' as math;
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'design.dart';

/// Display connected peer telemetry only. Resolving/retiring sessions and
/// missing counts are unknown, not zero. Never infer from advertised seeds.
String connectedPeerCaption(Map<String,dynamic> state,{bool unavailable=false}){
  if(!unavailable&&state['transport']=='http')return 'Direct HTTP stream';
  if(!unavailable&&const ['loading','buffering','ready'].contains(state['status'])){
    final count=state['peers'];
    if(count is int&&count>=0)return '$count ${count==1?'peer':'peers'} connected';
  }
  return 'Connected peers unavailable';
}

/// Shared presentation only; does not create timers for native polling or
/// alter startup, recovery, decoder or buffering decisions.
class MinimalPlaybackLoading extends StatelessWidget {
  final String caption,peerCaption;
  final bool large;
  const MinimalPlaybackLoading({super.key,required this.caption,required this.peerCaption,this.large=false});

  @override Widget build(BuildContext context)=>IgnorePointer(child:ColoredBox(
    color:Colors.black,
    child:Center(child:LayoutBuilder(builder:(context,limits){
      final size=(limits.maxHeight*.23).clamp(36.0,large?80.0:64.0).toDouble();
      return SingleChildScrollView(
        padding:const EdgeInsets.symmetric(horizontal:20,vertical:8),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          TaperedPlaybackSpinner(size:size),
          SizedBox(height:large?20:16),
          Semantics(liveRegion:true,child:Text(caption,textAlign:TextAlign.center,
            style:TextStyle(color:CinemaColors.ink,fontWeight:FontWeight.w500,fontSize:large?18:15))),
          const SizedBox(height:8),
          Text(peerCaption,textAlign:TextAlign.center,
            style:TextStyle(color:CinemaColors.muted,fontSize:large?14:12,
              fontFeatures:const [FontFeature.tabularFigures()])),
        ]),
      );
    })),
  ));
}

/// The painter is static; only its transform animates. Reduced-motion users
/// see the same orange arc without rotation. Ticker is disposed on removal.
class TaperedPlaybackSpinner extends StatefulWidget {
  final double size;
  const TaperedPlaybackSpinner({super.key,this.size=64});
  @override State<TaperedPlaybackSpinner> createState()=>_TaperedPlaybackSpinnerState();
}
class _TaperedPlaybackSpinnerState extends State<TaperedPlaybackSpinner> with SingleTickerProviderStateMixin {
  late final AnimationController rotation=AnimationController(vsync:this,duration:const Duration(milliseconds:1000));
  @override void didChangeDependencies(){
    super.didChangeDependencies();
    if(MediaQuery.disableAnimationsOf(context)||!TickerMode.of(context)){
      rotation.stop();
    }else if(!rotation.isAnimating){
      rotation.repeat();
    }
  }
  @override void dispose(){rotation.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>ExcludeSemantics(child:RotationTransition(
    turns:rotation,child:RepaintBoundary(child:CustomPaint(
      size:Size.square(widget.size),painter:const _TaperPainter()))));
}
class _TaperPainter extends CustomPainter {
  const _TaperPainter();
  @override void paint(Canvas canvas,Size size){
    final center=size.center(Offset.zero);
    final radius=size.shortestSide*.37;
    final paint=Paint()..isAntiAlias=true;
    const orange=Color(0xFFFF8617);
    // Connected overlapping round segments form a continuous tapered arc.
    for(var i=0;i<48;i++){
      final t=i/47;
      final angle=-math.pi/2+t*math.pi*1.58;
      final point=center+Offset(math.cos(angle),math.sin(angle))*radius;
      paint.color=orange.withValues(alpha:.15+.85*t);
      canvas.drawCircle(point,size.shortestSide*(.014+.043*t),paint);
    }
  }
  @override bool shouldRepaint(covariant _TaperPainter oldDelegate)=>false;
}

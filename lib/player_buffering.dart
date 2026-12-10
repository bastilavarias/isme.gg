import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Initialization is not evidence that video has reached the screen.
/// Native Cinema may report a frame before playback advances. Require
/// observed playback progress too; Compatibility uses progress as a proxy.
class PlayerStartupGate {
  PlayerStartupGate(Duration position):_lastPosition=position;
  Duration _lastPosition;
  Duration _progress=Duration.zero;
  static const minimumProgress=Duration(milliseconds:150);

  bool show({
    required VideoPlayerValue value,
    required bool wantsPlayback,
    required bool foreground,
    required bool frameRendered,
    required bool waitingForFrame,
    bool clockStalled=false,
  }){
    final delta=value.position-_lastPosition;
    _lastPosition=value.position;
    if(!wantsPlayback||!foreground||value.hasError||value.isCompleted)return false;
    if(value.isPlaying&&!value.isBuffering&&delta>Duration.zero){
      _progress+=delta;
    }
    return value.isBuffering||clockStalled||
      (waitingForFrame&&!frameRendered)||_progress<minimumProgress;
  }
}

/// Independent of the branded source/engine loading screen.
class PlayerBufferingIndicator extends StatefulWidget {
  final VideoPlayerValue value;
  final Duration initialPosition;
  final bool wantsPlayback,foreground,frameRendered,waitingForFrame,clockStalled;
  final Alignment alignment;
  final Widget? loadingContent;
  const PlayerBufferingIndicator({super.key,required this.value,
    required this.initialPosition,required this.wantsPlayback,required this.foreground,
    required this.frameRendered,required this.waitingForFrame,
    this.clockStalled=false,this.alignment=Alignment.center,this.loadingContent});
  @override State<PlayerBufferingIndicator> createState()=>_PlayerBufferingIndicatorState();
}
class _PlayerBufferingIndicatorState extends State<PlayerBufferingIndicator>{
  late final gate=PlayerStartupGate(widget.initialPosition);
  @override Widget build(BuildContext context){
    final visible=gate.show(value:widget.value,wantsPlayback:widget.wantsPlayback,
      foreground:widget.foreground,frameRendered:widget.frameRendered,
      waitingForFrame:widget.waitingForFrame,clockStalled:widget.clockStalled);
    if(!visible)return const SizedBox.shrink();
    if(widget.loadingContent!=null)return widget.loadingContent!;
    return IgnorePointer(child:Align(alignment:widget.alignment,child:
      Semantics(label:'Buffering video',liveRegion:true,child:const SizedBox(
        width:36,height:36,child:CircularProgressIndicator(strokeWidth:3,color:Colors.white)))));
  }
}

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Initialization is not evidence that video has reached the screen.
/// Compatibility playback uses advancing playback as a proxy; Native Cinema
/// uses its first-frame signal when available.
class PlayerStartupGate {
  PlayerStartupGate(Duration position):_lastPosition=position;
  Duration _lastPosition;
  bool _advanced=false;

  bool show({
    required VideoPlayerValue value,
    required bool wantsPlayback,
    required bool foreground,
    required bool frameRendered,
    required bool waitingForFrame,
  }){
    if(wantsPlayback&&foreground&&value.isPlaying&&!value.isBuffering&&
        value.position>_lastPosition){
      _advanced=true;
    }
    _lastPosition=value.position;
    if(!wantsPlayback||!foreground||value.hasError||value.isCompleted)return false;
    if(value.isBuffering)return true;
    return !frameRendered&&(waitingForFrame||!_advanced);
  }
}

/// Independent of the branded source/engine loading screen.
class PlayerBufferingIndicator extends StatefulWidget {
  final VideoPlayerValue value;
  final Duration initialPosition;
  final bool wantsPlayback,foreground,frameRendered,waitingForFrame;
  final Alignment alignment;
  const PlayerBufferingIndicator({super.key,required this.value,
    required this.initialPosition,required this.wantsPlayback,required this.foreground,
    required this.frameRendered,required this.waitingForFrame,
    this.alignment=Alignment.center});
  @override State<PlayerBufferingIndicator> createState()=>_PlayerBufferingIndicatorState();
}
class _PlayerBufferingIndicatorState extends State<PlayerBufferingIndicator>{
  late final gate=PlayerStartupGate(widget.initialPosition);
  @override Widget build(BuildContext context){
    final visible=gate.show(value:widget.value,wantsPlayback:widget.wantsPlayback,
      foreground:widget.foreground,frameRendered:widget.frameRendered,
      waitingForFrame:widget.waitingForFrame);
    if(!visible)return const SizedBox.shrink();
    return IgnorePointer(child:Align(alignment:widget.alignment,child:
      Semantics(label:'Buffering video',liveRegion:true,child:const SizedBox(
        width:36,height:36,child:CircularProgressIndicator(strokeWidth:3,color:Colors.white)))));
  }
}

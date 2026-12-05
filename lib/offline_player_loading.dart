import 'package:flutter/material.dart';
import 'playback_loading_caption.dart';
import 'playback_mascot.dart';

/// Local playback uses the same loading language as Cinema, without peer counts.
class OfflinePlayerLoading extends StatelessWidget {
  const OfflinePlayerLoading({super.key,this.caption='Opening downloaded video…',this.failed=false});
  final String caption;
  final bool failed;
  @override
  Widget build(BuildContext context)=>Center(child:SingleChildScrollView(
    padding:const EdgeInsets.all(24),
    child:Column(mainAxisSize:MainAxisSize.min,children:[
      PlaybackMascot(pose:failed?IsmePlaybackPose.failed:IsmePlaybackPose.starting,
        size:(MediaQuery.sizeOf(context).height*.24).clamp(48.0,120.0).toDouble()),
      const SizedBox(height:12),
      if(failed)Text(caption,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white))
      else ...[
        PlaybackLoadingCaption(caption:caption,style:const TextStyle(color:Colors.white)),
        const SizedBox(height:12),const PlaybackLoadingBar(),
      ],
    ]),
  ));
}

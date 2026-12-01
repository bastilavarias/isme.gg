import 'package:flutter/material.dart';

/// A missing event mapping is an unavailable state, not a channel picker.
/// The player stays on the same route and retries the publisher resolver.
class EventBroadcastUnavailable extends StatelessWidget {
  const EventBroadcastUnavailable({super.key,required this.onRetry});
  final VoidCallback onRetry;
  @override Widget build(BuildContext context)=>Material(
    color:Colors.black,
    child:Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(
      mainAxisSize:MainAxisSize.min,children:[
        const Icon(Icons.live_tv_outlined,size:40,color:Colors.white54),
        const SizedBox(height:16),
        const Text('Broadcast unavailable',style:TextStyle(fontSize:22,fontWeight:FontWeight.w600)),
        const SizedBox(height:16),
        FilledButton.icon(onPressed:onRetry,icon:const Icon(Icons.refresh),label:const Text('Retry')),
      ],
    ))),
  );
}

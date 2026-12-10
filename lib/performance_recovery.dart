import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'source_availability.dart';
import 'profile_store.dart';

/// Only disposable caches belong here. Never call the full application reset.
Future<void> clearPerformanceCaches(Future<void> Function() clearPlatformCaches) async {
  await clearPlatformCaches();
  await SourceAvailabilityService.shared.clear();
  PaintingBinding.instance.imageCache.clear();
  PaintingBinding.instance.imageCache.clearLiveImages();
}

Future<void> showPerformanceRecovery(BuildContext context,
    {required Future<void> Function() clear}) async {
  await showDialog<void>(context:context,barrierDismissible:false,
    builder:(_)=>PerformanceRecoveryDialog(clear:clear));
}

class PerformanceRecoveryDialog extends StatefulWidget {
  final Future<void> Function() clear;
  const PerformanceRecoveryDialog({super.key,required this.clear});
  @override State<PerformanceRecoveryDialog> createState()=>_PerformanceRecoveryDialogState();
}
class _PerformanceRecoveryDialogState extends State<PerformanceRecoveryDialog>{
  bool busy=false,done=false,failed=false;
  Future<void> recover()async{
    if(busy||done)return;
    setState((){busy=true;failed=false;});
    try{
      await widget.clear();
      if(mounted)setState(()=>done=true);
    }catch(_){
      if(mounted)setState(()=>failed=true);
    }finally{
      if(mounted)setState(()=>busy=false);
    }
  }
  @override Widget build(BuildContext context){
    final colors=Theme.of(context).colorScheme;
    return PopScope(canPop:!busy,child:Shortcuts(shortcuts:const {
      SingleActivator(LogicalKeyboardKey.select,includeRepeats:false):ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.enter,includeRepeats:false):ActivateIntent(),
    },child:AlertDialog(
      scrollable:true,
      icon:Icon(done?Icons.check_circle_outline:Icons.speed,color:colors.primary,size:36),
      title:Text(done?"You're all set!":'Is isme.gg getting slower?'),
      content:SizedBox(width:360,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(done?'Temporary data has been cleared. Enjoy a fresh isme.gg experience.':
          'If you are experiencing lag, slow loading, or playback issues, clearing temporary data may help restore performance.'),
        if(!done)...[
          const SizedBox(height:16),
          Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Icon(Icons.shield_outlined,color:colors.primary,size:20),
            const SizedBox(width:8),
            const Expanded(child:Text('Your watch history, My List, downloads and preferences will be preserved.')),
          ]),
        ],
        if(busy)...[const SizedBox(height:16),const LinearProgressIndicator()],
        if(failed)...[const SizedBox(height:12),Text('Could not finish clearing temporary data. Try again or continue.',
          style:TextStyle(color:colors.error))],
      ])),
      actions:done?[
        FilledButton(autofocus:true,onPressed:()=>Navigator.pop(context),child:const Text('Continue')),
      ]:[
        TextButton(autofocus:true,onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancel')),
        FilledButton(onPressed:busy?null:recover,child:Text(busy?'Clearing…':'Clear Local Data')),
      ],
    )));
  }
}

/// One prompt per fresh app mount. Do not build Home (or resume downloads)
/// until the choice completes. No persistent dismissal or timer.
class PerformanceRecoveryGate extends StatefulWidget {
  final Widget child;
  final Future<void> Function() clear;
  final ProfilePreferences? profile;
  const PerformanceRecoveryGate({super.key,required this.child,required this.clear,this.profile});
  @override State<PerformanceRecoveryGate> createState()=>_PerformanceRecoveryGateState();
}
class _PerformanceRecoveryGateState extends State<PerformanceRecoveryGate>{
  bool ready=false;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_)async{
      if(!mounted)return;
      final profile=widget.profile;
      if(profile!=null){
        final now=DateTime.now();
        if(!profile.recoveryDue(now)){if(mounted)setState(()=>ready=true);return;}
        try{await profile.markRecovery(now);}catch(_){if(mounted)setState(()=>ready=true);return;}
      }
      if(!mounted)return;
      await showPerformanceRecovery(context,clear:widget.clear);
      if(mounted)setState(()=>ready=true);
    });
  }
  @override Widget build(BuildContext context)=>ready?widget.child:const Scaffold(
    body:Center(child:Text('isme.gg',style:TextStyle(fontSize:36,fontWeight:FontWeight.w800))));
}

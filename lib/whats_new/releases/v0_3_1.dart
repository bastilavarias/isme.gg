import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV031(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_PlaybackDefaultsDialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _PlaybackDefaultsDialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _PlaybackDefaultsDialog({required this.version,required this.upgraded,
    required this.acknowledge});
  @override State<_PlaybackDefaultsDialog> createState()=>_PlaybackDefaultsDialogState();
}

class _PlaybackDefaultsDialogState extends State<_PlaybackDefaultsDialog>{
  bool busy=false;
  String? error;
  Future<void> confirm()async{
    if(busy)return;
    setState((){busy=true;error=null;});
    try{
      await widget.acknowledge();
      if(mounted)popCurrentPage(context);
    }catch(_){
      if(mounted)setState((){busy=false;error='Could not save. Please try again.';});
    }
  }
  @override Widget build(BuildContext context)=>WhatsNewDialog(
    version:widget.version,upgraded:widget.upgraded,busy:busy,onContinue:confirm,
    heading:'Faster starts. More movie time.',
    subtitle:"WHAT'S NEW · v${widget.version}",
    continueLabel:'Awesome!',
    headerGraphic:const Icon(Icons.bolt,size:44,color:CinemaColors.accent),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('Native Cinema is now your default playback engine on Android TV and mobile, designed to get you watching sooner.',textAlign:TextAlign.center),
      const Divider(),
      const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(Icons.verified_user_outlined,size:20,color:CinemaColors.accent),
        SizedBox(width:10),
        Expanded(child:Text('Automatic compatibility fallback remains available.')),
      ]),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
        style:TextStyle(color:Theme.of(context).colorScheme.error))),
    ]));
}

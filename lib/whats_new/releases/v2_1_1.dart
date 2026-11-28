import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV211(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>ScreenAwakeDialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class ScreenAwakeDialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const ScreenAwakeDialog({super.key,required this.version,required this.upgraded,
    required this.acknowledge});
  @override State<ScreenAwakeDialog> createState()=>_ScreenAwakeDialogState();
}

class _ScreenAwakeDialogState extends State<ScreenAwakeDialog> {
  bool busy=false;
  String? error;
  Future<void> confirm() async {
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
    headerGraphic:const Icon(Icons.tv,size:44,color:CinemaColors.accent),
    heading:'Uninterrupted entertainment.',
    subtitle:"WHAT'S NEW · v${widget.version}",
    content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text("We've improved screen-awake protection to prevent your TV from dimming or entering screensaver mode during playback."),
      const SizedBox(height:12),
      const Text('Sit back, relax, and enjoy your movie.',style:TextStyle(color:CinemaColors.muted)),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
        style:TextStyle(color:Theme.of(context).colorScheme.error))),
    ]));
}

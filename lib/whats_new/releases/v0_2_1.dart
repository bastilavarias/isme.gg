import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV021(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_VersionCorrectionDialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _VersionCorrectionDialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _VersionCorrectionDialog({required this.version,required this.upgraded,
    required this.acknowledge});
  @override State<_VersionCorrectionDialog> createState()=>_VersionCorrectionDialogState();
}

class _VersionCorrectionDialogState extends State<_VersionCorrectionDialog> {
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
    heading:"What's new in ${widget.version}",
    subtitle:'A smoother isme.gg experience.',
    continueLabel:'Continue watching',
    headerGraphic:const Icon(Icons.check_circle_outline,size:44,color:CinemaColors.accent),
    content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      for(final item in const [
        'Improved subtitle switching',
        'Improved screensaver protection during playback',
        'Native Direct and Fast Startup enabled by default',
        'Updated platform icons and Isme animations',
        'Corrected app version numbering',
      ]) Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Icon(Icons.check_circle_outline,size:20,color:CinemaColors.accent),
          const SizedBox(width:10),Expanded(child:Text(item)),
        ])),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
        style:TextStyle(color:Theme.of(context).colorScheme.error))),
    ]));
}

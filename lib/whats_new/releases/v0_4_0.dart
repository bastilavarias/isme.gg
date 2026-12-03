import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV040(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V040Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V040Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V040Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V040Dialog> createState()=>_V040DialogState();
}

class _V040DialogState extends State<_V040Dialog>{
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
  Widget feature(IconData icon,String heading,String description)=>Padding(
    padding:const EdgeInsets.symmetric(vertical:6),child:Row(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(icon,size:24,color:CinemaColors.accent),const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(heading,style:const TextStyle(fontWeight:FontWeight.w600)),
          Text(description,style:const TextStyle(fontSize:13,color:CinemaColors.muted)),
        ])),
      ]));
  @override Widget build(BuildContext context)=>WhatsNewDialog(
    version:widget.version,upgraded:widget.upgraded,busy:busy,onContinue:confirm,
    heading:"What's new in v0.4.0",
    subtitle:'Your movie nights just got better.',
    continueLabel:"Let's watch!",
    headerGraphic:const Text('isme.gg',style:TextStyle(fontSize:14,color:CinemaColors.muted)),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      const Divider(),
      feature(Icons.download_outlined,'Watch offline','Download and enjoy saved movies and episodes on Android Mobile and Windows.'),
      feature(Icons.signal_cellular_alt,'Smarter mobile playback','Lower quality on mobile data, with 1080p preferred on Wi-Fi.'),
      feature(Icons.verified_user_outlined,'More reliable playback','Improved movie and episode matching, source validation and playback recovery.'),
      feature(Icons.build_outlined,'Stability improvements','Android TV, Mobile and Windows fixes based on community feedback.'),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
        style:TextStyle(color:Theme.of(context).colorScheme.error))),
    ]));
}

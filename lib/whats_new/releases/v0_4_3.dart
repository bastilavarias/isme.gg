import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV043(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V043Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V043Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V043Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V043Dialog> createState()=>_V043DialogState();
}

class _V043DialogState extends State<_V043Dialog>{
  static const orange=Color(0xFFFF8617);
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
    padding:const EdgeInsets.symmetric(vertical:7),child:Row(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(padding:const EdgeInsets.all(10),
          decoration:BoxDecoration(color:const Color(0xFF29211A),borderRadius:BorderRadius.circular(10)),
          child:Icon(icon,size:24,color:orange)),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(heading,style:const TextStyle(fontWeight:FontWeight.w600)),
          Text(description,style:const TextStyle(fontSize:13,color:CinemaColors.muted)),
        ])),
      ]));
  @override Widget build(BuildContext context)=>Theme(
    data:Theme.of(context).copyWith(
      colorScheme:Theme.of(context).colorScheme.copyWith(primary:orange,onPrimary:const Color(0xFF111111))),
    child:WhatsNewDialog(
      version:widget.version,upgraded:widget.upgraded,busy:busy,onContinue:confirm,
      heading:"What's New",
      subtitle:'A smoother watching experience.',
      continueLabel:'Continue watching',
      headerGraphic:Column(mainAxisSize:MainAxisSize.min,children:[
        const Icon(Icons.auto_awesome,size:42,color:orange),
        Text('v${widget.version}',style:const TextStyle(color:orange,fontSize:14,fontWeight:FontWeight.w600)),
      ]),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        feature(Icons.refresh,'Improved playback recovery','Better handling of playback interruptions.'),
        feature(Icons.event_available_outlined,'More accurate availability','Coming soon indicators for known unreleased titles and clearer availability statuses.'),
        feature(Icons.hourglass_top_rounded,'Better loading experience','Clearer feedback when playback takes longer than usual.'),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
          style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
}

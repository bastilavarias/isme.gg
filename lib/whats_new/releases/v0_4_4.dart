import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV044(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V044Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V044Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V044Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V044Dialog> createState()=>_V044DialogState();
}

class _V044DialogState extends State<_V044Dialog>{
  static const orange=Color(0xFFF3A369);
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
      heading:"A smoother loading experience",
      subtitle:"What's new in v0.4.4",
      continueLabel:'Continue watching',
      headerGraphic:const Icon(Icons.refresh,size:42,color:orange),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        feature(Icons.hourglass_top_rounded,'New loading bar','Visible feedback while your video is preparing.'),
        feature(Icons.devices,'Consistent across devices','Android Mobile, Android TV and Windows.'),
        feature(Icons.schedule,'Better waiting experience','Clear feedback when playback takes longer.'),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
          style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
}

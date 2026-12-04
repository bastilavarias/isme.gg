import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV045(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V045Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V045Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V045Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V045Dialog> createState()=>_V045DialogState();
}

class _V045DialogState extends State<_V045Dialog>{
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
      heading:"You're not watching alone.",
      subtitle:"What's new in v0.4.5",
      continueLabel:'Continue watching',
      headerGraphic:const Icon(Icons.people_outline,size:42,color:orange),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Container(width:double.infinity,padding:const EdgeInsets.all(12),
          decoration:BoxDecoration(color:const Color(0xFF1C1C1C),borderRadius:BorderRadius.circular(12)),
          child:const Column(mainAxisSize:MainAxisSize.min,children:[
            Row(mainAxisSize:MainAxisSize.min,children:[
              Icon(Icons.circle,size:9,color:Color(0xFF22C55E)),SizedBox(width:8),
              Text('3 Online',style:TextStyle(fontSize:22,fontWeight:FontWeight.w700)),
            ]),
            SizedBox(height:4),
            Text('Example live online indicator',style:TextStyle(fontSize:12,color:CinemaColors.muted)),
          ])),
        const SizedBox(height:8),
        feature(Icons.people_outline,'Live online counter','See how many people are using isme.gg right now.'),
        feature(Icons.shield_outlined,'Privacy first','No accounts, device identifiers or watch history collected.'),
        feature(Icons.bolt,'Lightweight by design','No interruptions to your streaming experience.'),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
          style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
}

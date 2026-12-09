import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../whats_new_dialog.dart';

Widget buildV053(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V053Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V053Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V053Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V053Dialog> createState()=>_V053DialogState();
}

class _V053DialogState extends State<_V053Dialog>{
  static const orange=Color(0xFFFF922B);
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
    padding:const EdgeInsets.symmetric(vertical:4),child:Row(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(padding:const EdgeInsets.all(8),
          decoration:BoxDecoration(color:const Color(0xFF302216),borderRadius:BorderRadius.circular(10)),
          child:Icon(icon,size:24,color:orange)),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(heading,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w600)),
          Text(description,style:const TextStyle(fontSize:13,color:Color(0xFFB0B0B0))),
        ])),
      ]));
  @override Widget build(BuildContext context)=>Theme(
    data:Theme.of(context).copyWith(
      colorScheme:Theme.of(context).colorScheme.copyWith(primary:const Color(0xFFF58B26),onPrimary:const Color(0xFF141414))),
    child:WhatsNewDialog(
      version:widget.version,upgraded:widget.upgraded,busy:busy,onContinue:confirm,
      heading:'A better playback experience.',
      headingStyle:const TextStyle(color:Colors.white,fontSize:26,fontWeight:FontWeight.w700),
      subtitle:'',
      continueLabel:'Continue watching',
      headerGraphic:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        const Icon(Icons.auto_awesome,color:orange,size:22),
        const SizedBox(width:8),
        Flexible(child:Text("WHAT'S NEW · v${widget.version}",style:const TextStyle(color:orange,fontSize:13,fontWeight:FontWeight.w600))),
      ]),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Divider(color:Color(0xFF333333)),
        feature(Icons.bolt,'Improved playback startup','More efficient media preparation.'),
        feature(Icons.verified_user_outlined,'More reliable streaming','Improved buffering and automatic recovery.'),
        feature(Icons.closed_caption_outlined,'Better subtitles','Improved subtitle selection and readability.'),
        feature(Icons.settings_outlined,'Simplified settings','Fewer experimental options. Just press play.'),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
          style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
}

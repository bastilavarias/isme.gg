import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV048(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V048Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V048Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V048Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V048Dialog> createState()=>_V048DialogState();
}

class _V048DialogState extends State<_V048Dialog>{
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
          decoration:BoxDecoration(color:const Color(0xFF332417),borderRadius:BorderRadius.circular(10)),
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
      headingStyle:const TextStyle(color:orange,fontSize:26,fontWeight:FontWeight.w700),
      subtitle:'Your downloads. Your choice.',
      continueLabel:'Continue',
      headerGraphic:Row(children:[
        const Text.rich(TextSpan(style:TextStyle(fontSize:17,fontWeight:FontWeight.w700),children:[
          TextSpan(text:'isme'),TextSpan(text:'.gg',style:TextStyle(color:orange)),
        ])),
        const Spacer(),
        Text('v${widget.version}',style:const TextStyle(fontSize:12,color:CinemaColors.muted)),
      ]),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Divider(),
        feature(Icons.video_library_outlined,'Manual source selection','Choose exactly which source you want to download.'),
        feature(Icons.bolt,'Automatic downloads','Let isme.gg select a source for you.'),
        feature(Icons.layers_outlined,'Flexible bulk downloads','Select different sources for individual episodes.'),
        feature(Icons.verified_user_outlined,'Persistent source selection','Resume downloads without switching your selected source.'),
        const SizedBox(height:8),
        const Text('Available on mobile and Windows.',style:TextStyle(fontSize:12,color:CinemaColors.muted)),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
          style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
}

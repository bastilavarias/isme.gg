import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV070(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V070Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V070Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V070Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V070Dialog> createState()=>_V070DialogState();
}

class _V070DialogState extends State<_V070Dialog>{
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
    padding:const EdgeInsets.symmetric(vertical:4),child:Row(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(padding:const EdgeInsets.all(8),
          decoration:BoxDecoration(color:const Color(0xFF332417),borderRadius:BorderRadius.circular(10)),
          child:Icon(icon,size:22,color:orange)),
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
      subtitle:'Smarter source selection, faster switching, and binge upgrades.',
      continueLabel:'Continue',
      headerGraphic:Row(children:[
        const Text.rich(TextSpan(style:TextStyle(fontSize:17,fontWeight:FontWeight.w700),children:[
          TextSpan(text:'isme'),TextSpan(text:'.',style:TextStyle(color:orange)),TextSpan(text:'gg'),
        ])),
        const Spacer(),
        Text('v${widget.version}',style:const TextStyle(fontSize:12,color:CinemaColors.muted)),
      ]),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Divider(),
        feature(Icons.cloud_sync_rounded,'Live source rules & merged providers','Automatically ranks cleaner sources across multiple providers without waiting for app updates.'),
        feature(Icons.swap_horiz_rounded,'Source badges & one-tap switching','See quality, peer speed, and file size at a glance, or skip a bad copy in one tap.'),
        feature(Icons.fast_forward_rounded,'Skip Intro & faster next episodes','Jump past episode intros with a single tap and pre-buffer the next episode near the end.'),
        feature(Icons.qr_code_2_rounded,'Account-free LAN QR sync','Transfer local profiles, My List, and watch progress between devices over local Wi-Fi.'),
        const SizedBox(height:8),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
          style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
}

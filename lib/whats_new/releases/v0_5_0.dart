import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV050(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V050Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V050Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V050Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V050Dialog> createState()=>_V050DialogState();
}

class _V050DialogState extends State<_V050Dialog>{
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
      subtitle:'A better way to watch.',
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
        feature(Icons.settings_outlined,'Redesigned player settings','Quality, audio, subtitles and playback controls in one place.'),
        feature(Icons.signal_cellular_alt,'Easy quality switching','Choose your resolution without browsing individual sources.'),
        feature(Icons.bolt,'Smarter playback engine','Improved codec compatibility and decoder recovery.'),
        feature(Icons.autorenew,'Better loading experience','See when your video is preparing or buffering.'),
        feature(Icons.tune,'More playback controls','Adjust playback speed, volume and picture size.'),
        const SizedBox(height:8),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
          style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
}

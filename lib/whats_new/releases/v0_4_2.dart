import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV042(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V042Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V042Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V042Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V042Dialog> createState()=>_V042DialogState();
}

class _V042DialogState extends State<_V042Dialog>{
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
    heading:"What's new in v0.4.2",
    subtitle:'',
    continueLabel:"Let's watch!",
    headerGraphic:const Text('isme.gg',style:TextStyle(fontSize:14,color:CinemaColors.muted)),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      const Divider(),
      feature(Icons.check_circle_outline,'Know before you watch','See whether a source has been found before pressing Play.'),
      feature(Icons.bolt_outlined,'Lightweight availability checks','Quick, unobtrusive checks without interrupting your browsing experience.'),
      feature(Icons.calendar_today_outlined,'Coming soon',"Know when upcoming episodes haven't aired yet."),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
        style:TextStyle(color:Theme.of(context).colorScheme.error))),
    ]));
}

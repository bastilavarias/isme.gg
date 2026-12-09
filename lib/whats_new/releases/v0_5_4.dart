import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../whats_new_dialog.dart';

Widget buildV054(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_V054Dialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _V054Dialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _V054Dialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_V054Dialog> createState()=>_V054DialogState();
}

class _V054DialogState extends State<_V054Dialog>{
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
    padding:const EdgeInsets.symmetric(vertical:6),child:Row(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(icon,size:26,color:orange),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(heading,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w600)),
          Text(description,style:const TextStyle(fontSize:13,color:Color(0xFFB0B0B0))),
        ])),
      ]));
  @override Widget build(BuildContext context)=>Theme(
    data:Theme.of(context).copyWith(
      colorScheme:Theme.of(context).colorScheme.copyWith(primary:orange,onPrimary:const Color(0xFF111111))),
    child:WhatsNewDialog(
      version:widget.version,upgraded:widget.upgraded,busy:busy,onContinue:confirm,
      heading:'Always free. Never for sale.',
      headingStyle:const TextStyle(color:Colors.white,fontSize:26,fontWeight:FontWeight.w700),
      subtitle:'isme.gg v${widget.version}',
      continueLabel:'Continue watching',
      headerGraphic:const Text('🐕',style:TextStyle(fontSize:38)),
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Center(child:Text("Movie nights shouldn't come with a price tag.",textAlign:TextAlign.center)),
        const SizedBox(height:8),
        const Divider(color:Color(0xFF333333)),
        feature(Icons.verified_user_outlined,'100% free','No subscriptions, activation fees or premium access.'),
        feature(Icons.refresh,'Always up to date','Required updates keep everyone on the latest version.'),
        feature(Icons.campaign_outlined,'System announcements','Important information directly inside the app.'),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
          style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
}

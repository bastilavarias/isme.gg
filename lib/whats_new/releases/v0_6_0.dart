import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../wordmark.dart';
import '../whats_new_dialog.dart';

Widget buildV060(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_GlobalReleaseDialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _GlobalReleaseDialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _GlobalReleaseDialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_GlobalReleaseDialog> createState()=>_GlobalReleaseDialogState();
}
class _GlobalReleaseDialogState extends State<_GlobalReleaseDialog>{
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
    padding:const EdgeInsets.symmetric(vertical:5),child:Row(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(icon,size:24,color:Wordmark.suffixColor),const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(heading,style:const TextStyle(fontWeight:FontWeight.w600)),
          Text(description,style:const TextStyle(fontSize:13,color:Color(0xFFB7AFA7))),
        ])),
      ]));
  @override Widget build(BuildContext context)=>Theme(
    data:Theme.of(context).copyWith(colorScheme:Theme.of(context).colorScheme.copyWith(
      primary:Wordmark.suffixColor,onPrimary:const Color(0xFF151515))),
    child:WhatsNewDialog(version:widget.version,upgraded:widget.upgraded,busy:busy,onContinue:confirm,
      heading:'Your cinema. Your world.',
      subtitle:'Introducing isme.gg v${widget.version}',
      headingStyle:const TextStyle(fontSize:24,fontWeight:FontWeight.w700,color:Colors.white),
      headerGraphic:const Wordmark(size:32),
      continueLabel:'Continue to isme.gg',
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        feature(Icons.public,'Explore the world','Discover movies and series from different regions.'),
        feature(Icons.people_outline,'Make it yours','Create personalized profiles for everyone.'),
        feature(Icons.play_circle_outline,'Refined playback','Improved source selection and recovery.'),
        const SizedBox(height:8),
        Container(padding:const EdgeInsets.all(12),
          decoration:BoxDecoration(color:const Color(0xFF302820),borderRadius:BorderRadius.circular(8)),
          child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Important upgrade notice',style:TextStyle(fontWeight:FontWeight.w600,color:Wordmark.suffixColor)),
            SizedBox(height:4),
            Text('This update introduces a new local profile system. Previous watch history, My List and legacy profiles will reset once. Exported media will not be deleted.',style:TextStyle(fontSize:13)),
          ])),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])));
}

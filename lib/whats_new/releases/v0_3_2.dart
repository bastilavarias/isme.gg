import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../back_navigation.dart';
import '../../design.dart';
import '../whats_new_dialog.dart';

Widget buildV032(SharedPreferences prefs,String version,bool upgraded,
    Future<void> Function() acknowledge)=>_PlaybackDetailsDialog(
      version:version,upgraded:upgraded,acknowledge:acknowledge);

class _PlaybackDetailsDialog extends StatefulWidget {
  final String version;
  final bool upgraded;
  final Future<void> Function() acknowledge;
  const _PlaybackDetailsDialog({required this.version,required this.upgraded,required this.acknowledge});
  @override State<_PlaybackDetailsDialog> createState()=>_PlaybackDetailsDialogState();
}
class _PlaybackDetailsDialogState extends State<_PlaybackDetailsDialog>{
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
    heading:"Know what you're watching.",
    subtitle:"WHAT'S NEW · v${widget.version}",
    continueLabel:'Awesome!',
    headerGraphic:const Icon(Icons.movie_creation_outlined,size:44,color:CinemaColors.accent),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('More visibility. Less guesswork.',textAlign:TextAlign.center,
        style:TextStyle(color:CinemaColors.muted)),
      const Divider(),
      feature(Icons.closed_caption_outlined,'Active subtitles','Easily identify your selected subtitle track.'),
      feature(Icons.monitor,'Playback source details','See the actual video filename and resolution.'),
      feature(Icons.grid_view,'Better desktop discovery','Restored platform catalogs, weekly Top 10 rankings and zero API-key setup.'),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
        style:TextStyle(color:Theme.of(context).colorScheme.error))),
    ]));
}

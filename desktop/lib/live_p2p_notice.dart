import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const liveP2pAcknowledgmentKey='desktop.live.p2pAcknowledged.v1';

/// Selecting the explicitly labeled play action acknowledges P2P once.
/// No separate confirmation dialog or setup gate is needed.
class LiveP2pNotice extends StatelessWidget {
  const LiveP2pNotice({super.key});
  @override Widget build(BuildContext context)=>const Padding(
    padding:EdgeInsets.symmetric(vertical:8),
    child:Text('Live playback uses P2P and may upload media to other viewers. Play only broadcasts you are permitted to receive and share.',
      style:TextStyle(fontSize:12,color:Colors.white70)),
  );
}

bool liveP2pAcknowledged(SharedPreferences? prefs)=>
  prefs?.getBool(liveP2pAcknowledgmentKey)??false;

Future<void> acknowledgeLiveP2p(SharedPreferences? prefs)async{
  if(prefs==null||liveP2pAcknowledged(prefs))return;
  try{await prefs.setBool(liveP2pAcknowledgmentKey,true);}catch(_){}
}

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class VersionPill extends StatelessWidget {
  const VersionPill({super.key,required this.version,this.accent=const Color(0xFFFF8617)});
  final String version;
  final Color accent;
  @override Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:7,vertical:3),
    decoration:BoxDecoration(color:accent.withValues(alpha:.12),borderRadius:BorderRadius.circular(20)),
    child:Text(version.isEmpty?'—':version.startsWith('v')?version:'v$version',
      maxLines:1,style:TextStyle(color:accent,fontSize:10,fontWeight:FontWeight.w600)));
}

class SystemNotice extends StatefulWidget {
  const SystemNotice({super.key,required this.onReport,this.accent=const Color(0xFFFF8617),this.reportFocus,this.tv=false,this.fetchRemote=true});
  final VoidCallback onReport;
  final Color accent;
  final FocusNode? reportFocus;
  final bool tv,fetchRemote;
  static const warning='isme.gg is free and not for sale. Never pay for the app or activation codes. Please report anyone selling it.';
  static const manifestUrl='https://bastilavarias.github.io/isme.gg/data/announcement.json';
  static String? parseAnnouncement(String body){
    if(body.length>4096)return null;
    try{
      final json=jsonDecode(body);
      if(json is! Map||json['enabled']!=true||json['message'] is! String)return null;
      final text=(json['message'] as String).trim();
      return text.isNotEmpty&&text.length<=200?text:null;
    }catch(_){return null;}
  }
  @override State<SystemNotice> createState()=>_SystemNoticeState();
}
class _SystemNoticeState extends State<SystemNotice>{
  String? announcement;
  @override void initState(){super.initState();if(widget.fetchRemote)load();}
  Future<void> load()async{
    final client=http.Client();
    try{
      final response=await client.get(Uri.parse(SystemNotice.manifestUrl)).timeout(const Duration(seconds:5));
      if(response.statusCode==200&&response.bodyBytes.length<=4096&&mounted){
        setState(()=>announcement=SystemNotice.parseAnnouncement(response.body));
      }
    }catch(_){/* The built-in anti-resale warning always remains visible. */}
    finally{client.close();}
  }
  @override Widget build(BuildContext context)=>Material(
    color:widget.accent.withValues(alpha:.10),
    child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:4),
      child:Row(children:[
        Icon(Icons.campaign_outlined,color:widget.accent,size:19),
        const SizedBox(width:8),
        Expanded(child:Text(announcement==null?SystemNotice.warning:
          '${SystemNotice.warning}\n$announcement',style:TextStyle(fontSize:widget.tv?13:11))),
        TextButton(focusNode:widget.reportFocus,onPressed:widget.onReport,style:TextButton.styleFrom(foregroundColor:widget.accent),
          child:Text('Report seller',style:TextStyle(fontSize:widget.tv?13:11))),
      ])));
}

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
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
  const SystemNotice({super.key,required this.onReport,this.accent=const Color(0xFFFF8617),
    this.reportFocus,this.hideFocus,this.tv=false,this.fetchRemote=true,this.prefs,this.onHidden});
  final VoidCallback onReport;
  final VoidCallback? onHidden;
  final Color accent;
  final FocusNode? reportFocus,hideFocus;
  final SharedPreferences? prefs;
  final bool tv,fetchRemote;
  static const preferenceKey='isme-anti-resale-hidden-v1';
  static bool visible(SharedPreferences prefs)=>prefs.getBool(preferenceKey)!=true;
  static Future<void> setVisible(SharedPreferences prefs,bool value)async{
    if(!await prefs.setBool(preferenceKey,!value))throw StateError('Could not save notice preference');
  }
  static const warning='isme.gg is free and not for sale.';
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
  bool locallyHidden=false,saving=false;
  bool get visible=>widget.prefs==null?!locallyHidden:SystemNotice.visible(widget.prefs!);
  @override void initState(){super.initState();if(widget.fetchRemote)load();}
  Future<void> load()async{
    final client=http.Client();
    try{
      final response=await client.get(Uri.parse(SystemNotice.manifestUrl)).timeout(const Duration(seconds:5));
      if(response.statusCode==200&&response.bodyBytes.length<=4096&&mounted){
        setState(()=>announcement=SystemNotice.parseAnnouncement(response.body));
      }
    }catch(_){}
    finally{client.close();}
  }
  Future<void> hide()async{
    if(saving)return;
    setState(()=>saving=true);
    try{
      if(widget.prefs!=null)await SystemNotice.setVisible(widget.prefs!,false);
      if(!mounted)return;
      setState(()=>locallyHidden=true);
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)widget.onHidden?.call();});
    }catch(_){if(mounted)ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Could not hide notice.')));}
    finally{if(mounted)setState(()=>saving=false);}
  }
  ButtonStyle get actionStyle=>ButtonStyle(
    minimumSize:const WidgetStatePropertyAll(Size(72,40)),
    foregroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.focused)?Colors.black:widget.accent),
    backgroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.focused)?widget.accent:widget.accent.withValues(alpha:.10)),
    shape:WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius:BorderRadius.circular(6))),
  );
  @override Widget build(BuildContext context)=>Column(mainAxisSize:MainAxisSize.min,children:[
    if(visible)Material(color:widget.accent.withValues(alpha:.10),child:Padding(
      padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        Row(children:[
          Icon(Icons.campaign_outlined,color:widget.accent,size:20),const SizedBox(width:8),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(SystemNotice.warning,style:TextStyle(fontSize:widget.tv?14:12,fontWeight:FontWeight.w600)),
            Text('Never pay for the app or activation codes.',style:TextStyle(fontSize:widget.tv?12:11)),
          ])),
        ]),
        const SizedBox(height:4),
        Wrap(alignment:WrapAlignment.end,spacing:8,runSpacing:4,children:[
          TextButton(focusNode:widget.reportFocus,onPressed:widget.onReport,style:actionStyle,child:const Text('Report seller')),
          TextButton(focusNode:widget.hideFocus,onPressed:saving?null:hide,style:actionStyle,child:const Text('Hide')),
        ]),
      ]))),
    if(announcement!=null)Material(color:widget.accent.withValues(alpha:.08),child:Padding(
      padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),child:Row(children:[
        Icon(Icons.info_outline,color:widget.accent,size:18),const SizedBox(width:8),
        Expanded(child:Text(announcement!,style:TextStyle(fontSize:widget.tv?13:11))),
      ]))),
  ]);
}

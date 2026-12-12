import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../back_navigation.dart';
import '../design.dart';
import '../playback_mascot.dart';
import '../wordmark.dart';

const holidayPreview = bool.fromEnvironment('ISME_HOLIDAY_PREVIEW');
const holidaySeenKey = 'isme-holiday-2026-seen';
bool holidayActive(DateTime now) => !now.isBefore(DateTime(2026,12,12)) &&
    now.isBefore(DateTime(2027,1,2));

Future<Uint8List?> loadHolidayQr() async {
  try {
    final data = await rootBundle.load('assets/holiday/donation-qr.jpg');
    return data.buffer.asUint8List(data.offsetInBytes,data.lengthInBytes);
  } catch (_) { return null; }
}

class HolidayScreen extends StatefulWidget {
  final bool tv;
  final Uint8List? qr;
  final Future<void> Function() acknowledge;
  final VoidCallback? onFacebook;
  const HolidayScreen({super.key,required this.tv,required this.qr,
    required this.acknowledge,this.onFacebook});
  @override State<HolidayScreen> createState()=>_HolidayScreenState();
}

class _HolidayScreenState extends State<HolidayScreen> {
  bool busy=false;
  Future<void> close() async {
    if(busy)return;
    setState(()=>busy=true);
    try {
      await widget.acknowledge();
      if(mounted)popCurrentPage(context);
    } catch (_) {
      if(mounted){
        setState(()=>busy=false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save. Please try again.')));
      }
    }
  }
  Widget qrImage(double size)=>Container(
    color:Colors.white,padding:const EdgeInsets.all(4),width:size,height:size,
    child:Image.memory(widget.qr!,fit:BoxFit.contain,filterQuality:FilterQuality.high,
      semanticLabel:'Optional donation payment QR code',
      errorBuilder:(_,__,___)=>const Center(child:Icon(Icons.error_outline,color:Colors.black))));
  Future<void> enlarge() async {
    if(widget.qr==null)return;
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Namamasko po!',textAlign:TextAlign.center),
      scrollable:true,
      content:Center(child:qrImage(math.min(440.0,math.min(
        MediaQuery.sizeOf(ctx).width-96,MediaQuery.sizeOf(ctx).height-200)).clamp(64.0,440.0).toDouble())),
      actions:[FilledButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))],
    ));
  }
  Widget mascot(double size)=>SizedBox.square(dimension:size,child:Stack(children:[
    PlaybackMascot(pose:IsmePlaybackPose.holiday,size:size),
    if(widget.qr!=null)Positioned(
      left:size*.315,top:size*.61,width:size*.37,height:size*.37,
      child:RemoteTile(label:'Enlarge optional donation QR',revealOnFocus:false,
        onPressed:enlarge,child:qrImage(size*.37))),
  ]));
  Widget greeting(bool wide)=>Column(mainAxisSize:MainAxisSize.min,
    crossAxisAlignment:wide?CrossAxisAlignment.start:CrossAxisAlignment.center,
    children:[
      const Wordmark(size:28),const SizedBox(height:8),
      Text('Happy Holidays!',textAlign:wide?TextAlign.start:TextAlign.center,
        style:TextStyle(fontSize:wide?42:26,fontWeight:FontWeight.w700,height:1.15)),
      const SizedBox(height:6),
      Text('Sit back and relax with isme.gg.',textAlign:wide?TextAlign.start:TextAlign.center,
        style:TextStyle(fontSize:wide?20:14,color:Wordmark.suffixColor,fontWeight:FontWeight.w500)),
    ]);
  Widget actions()=>Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    FilledButton(autofocus:true,onPressed:busy?null:close,
      style:ButtonStyle(minimumSize:const WidgetStatePropertyAll(Size(0,48)),
        backgroundColor:const WidgetStatePropertyAll(Wordmark.suffixColor),
        foregroundColor:const WidgetStatePropertyAll(Color(0xFF151515)),
        side:WidgetStateProperty.resolveWith((states)=>BorderSide(
          color:states.contains(WidgetState.focused)?Colors.white:Colors.transparent,width:3))),
      child:Text(busy?'Saving…':'Enjoy the holidays')),
    if(widget.onFacebook!=null)TextButton(onPressed:widget.onFacebook,
      child:const Text('Follow us on Facebook')),
  ]);
  Widget gift(double size)=>Column(mainAxisSize:MainAxisSize.min,children:[
    mascot(size),
    if(widget.qr!=null)...[
      const Text('Namamasko po!',style:TextStyle(fontSize:17,fontWeight:FontWeight.w600,color:Wordmark.suffixColor)),
      const Text('Optional gifts for Isme.',textAlign:TextAlign.center,style:TextStyle(fontSize:12,color:CinemaColors.muted)),
      Text(widget.tv?'Select QR to enlarge':'Tap QR to enlarge',
        style:const TextStyle(fontSize:11,color:CinemaColors.muted)),
    ],
    const Text('Always free. Always ad-free.',textAlign:TextAlign.center,
      style:TextStyle(fontSize:12,color:CinemaColors.muted)),
  ]);
  Widget mobile(double width,double height){
    final largeText=MediaQuery.textScalerOf(context).scale(14)>19;
    final size=math.min(width,math.max(120.0,height-(widget.onFacebook==null?340:395))).clamp(120.0,310.0).toDouble();
    final content=Column(mainAxisSize:MainAxisSize.min,children:[
      greeting(false),const SizedBox(height:6),gift(size),const SizedBox(height:12),
    ]);
    // Keep the primary action pinned while only the content may scroll on tiny screens.
    return Column(children:[
      Expanded(child:LayoutBuilder(builder:(ctx,c)=>SingleChildScrollView(
        physics:(!largeText&&height>=440)?const ClampingScrollPhysics():null,
        child:ConstrainedBox(constraints:BoxConstraints(minHeight:c.maxHeight),
          child:Center(child:content))))),
      actions(),
    ]);
  }
  Widget landscape(double width,double height){
    final size=math.min(width*.44,height-100).clamp(140.0,350.0).toDouble();
    return Center(child:SingleChildScrollView(child:Row(children:[
      Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        greeting(true),const SizedBox(height:16),
        const Text('Grab your popcorn, get cozy, and enjoy the season.',style:TextStyle(color:CinemaColors.muted)),
        const SizedBox(height:24),actions(),
      ])),const SizedBox(width:28),Expanded(child:gift(size)),
    ])));
  }
  @override Widget build(BuildContext context)=>BackNavigationScope(onBack:close,
    child:Shortcuts(shortcuts:const {
      SingleActivator(LogicalKeyboardKey.select,includeRepeats:false):ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.enter,includeRepeats:false):ActivateIntent(),
    },child:Scaffold(backgroundColor:const Color(0xFF151517),body:SafeArea(
      child:Padding(padding:EdgeInsets.symmetric(horizontal:widget.tv?40:20,vertical:12),
        child:LayoutBuilder(builder:(ctx,c)=>
          c.maxWidth>=640&&c.maxWidth>c.maxHeight
            ?landscape(c.maxWidth,c.maxHeight)
            :mobile(c.maxWidth,c.maxHeight))),
    ))));
}

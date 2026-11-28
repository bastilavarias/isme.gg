import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/playback_mascot.dart';
import 'desktop_style.dart';
import 'native_engine.dart';

const desktopSetupKey='desktop.setup.v2';
const desktopMotionKey='desktop.reduceMotion';

/// First-run guide uses actual capabilities, not copied extension or network gates.
class DesktopSetup extends StatefulWidget{
  final List<Movie> artwork;
  final bool reduceMotion;
  final ValueChanged<bool> onMotion;
  final Future<void> Function() onFinish;
  const DesktopSetup({super.key,required this.artwork,required this.reduceMotion,
    required this.onMotion,required this.onFinish});
  @override State<DesktopSetup> createState()=>_DesktopSetupState();
}
class _DesktopSetupState extends State<DesktopSetup>{
  int step=-1;
  bool busy=false;
  static const steps=['Playback','Interface','Ready'];
  static const icons=[Icons.play_circle_outline,Icons.desktop_windows_outlined,Icons.check_circle_outline];
  Future<void> finish()async{
    if(busy)return;
    setState(()=>busy=true);
    try{await widget.onFinish();}
    catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save setup. Please retry.')));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Stack(fit:StackFit.expand,children:[
    if(widget.artwork.isNotEmpty)IgnorePointer(child:ClipRect(child:ImageFiltered(
      imageFilter:ui.ImageFilter.blur(sigmaX:9,sigmaY:9),child:Transform.rotate(angle:-.15,
        child:Transform.scale(scale:1.25,child:LayoutBuilder(builder:(context,box){
          final count=(box.maxWidth/150).ceil().clamp(4,12).toInt();
          return GridView.builder(physics:const NeverScrollableScrollPhysics(),
            gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:count,
              childAspectRatio:.68,crossAxisSpacing:12,mainAxisSpacing:12),itemCount:count*6,
            itemBuilder:(_,i)=>CinemaArt(widget.artwork[i%widget.artwork.length].poster));
        })))))),
    const ColoredBox(color:Color(0xD0080808)),
    Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
      child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
        if(step>=0)Row(children:[
          for(var i=0;i<steps.length;i++)...[
            Expanded(child:Column(children:[
              IconButton(tooltip:steps[i],onPressed:i<=step?()=>setState(()=>step=i):null,
                style:IconButton.styleFrom(backgroundColor:i<=step?DesktopStyle.ink:DesktopStyle.control,
                  foregroundColor:i<=step?DesktopStyle.canvas:DesktopStyle.muted),
                icon:Icon(icons[i])),
              const SizedBox(height:6),
              Text(steps[i],style:TextStyle(fontSize:11,color:i<=step?DesktopStyle.ink:DesktopStyle.muted)),
            ])),
          ],
        ]),
        if(step>=0)Padding(padding:const EdgeInsets.symmetric(vertical:16),child:LinearProgressIndicator(
          value:(step+1)/steps.length,color:DesktopStyle.ink,backgroundColor:DesktopStyle.control,minHeight:3)),
        Flexible(child:AnimatedSwitcher(duration:DesktopStyle.motion(context),child:SingleChildScrollView(
          key:ValueKey(step),child:step<0?Column(mainAxisSize:MainAxisSize.min,children:[
            const PlaybackMascot(pose:IsmePlaybackPose.finding,size:156),
            const SizedBox(height:14),
            const Text('isme.gg',style:TextStyle(fontSize:44,fontWeight:FontWeight.w800)),
            const SizedBox(height:10),
            const Text('Welcome to your cinema',textAlign:TextAlign.center,
              style:TextStyle(fontSize:23,fontWeight:FontWeight.w700)),
            const SizedBox(height:12),
            const Text('Set up your desktop experience. Your watch history and preferences stay on this computer.',
              textAlign:TextAlign.center,style:TextStyle(color:DesktopStyle.muted,height:1.6)),
          ]):Padding(padding:const EdgeInsets.symmetric(vertical:20),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              if(step==0)...[
                const Text('Playback setup',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
                const SizedBox(height:16),
                const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.folder_open),
                  title:Text('Local video'),subtitle:Text('Open media files you already have permission to watch.')),
                ListTile(contentPadding:EdgeInsets.zero,
                  leading:Icon(DesktopNativeEngine.available?Icons.check_circle_outline:Icons.info_outline,
                    color:DesktopNativeEngine.available?DesktopStyle.accent:DesktopStyle.muted),
                  title:Text(DesktopNativeEngine.available?'Native engine detected':'Native engine not prepared'),
                  subtitle:Text(DesktopNativeEngine.available?'Online playback can be attempted. Availability depends on the source.':
                    'You can still browse the catalog and open local files. Online playback requires the desktop engine.')),
                const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.storage_outlined),
                  title:Text('Temporary cache'),subtitle:Text('Playback uses local temporary storage, subject to the existing 7 GiB selected-file limit.')),
              ]else if(step==1)...[
                const Text('Make it comfortable',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
                const SizedBox(height:12),
                SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Reduce motion'),
                  subtitle:const Text('Use fewer transitions and disable hover expansion animations.'),
                  value:widget.reduceMotion,onChanged:widget.onMotion),
                const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.keyboard_outlined),
                  title:Text('Keyboard shortcuts'),subtitle:Text('Ctrl+K Search, Ctrl+O Open file, Ctrl+R Refresh, Escape Back')),
              ]else...[
                const Text('Ready to explore',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
                const SizedBox(height:14),
                const Text('Discover movies and series, create your own list, and resume where you left off. You can revisit setup from Settings.'),
              ],
            ]),
          ),
        ))),
        const SizedBox(height:22),
        Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(
          color:DesktopStyle.rail,borderRadius:BorderRadius.circular(DesktopStyle.radius)),
          child:Row(children:[
            if(step>=0)OutlinedButton(onPressed:busy?null:()=>setState(()=>step--),child:const Text('Previous')),
            const Spacer(),
            FilledButton(onPressed:busy?null:step<2?()=>setState(()=>step++):()=>unawaited(finish()),
              style:FilledButton.styleFrom(backgroundColor:DesktopStyle.ink,foregroundColor:DesktopStyle.canvas),
              child:Text(step<0?'Start setup':step<2?'Next':'Open isme.gg')),
          ])),
      ]))),
    ),
  ]);
}

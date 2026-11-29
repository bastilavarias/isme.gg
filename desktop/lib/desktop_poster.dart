import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/engine.dart';
import 'desktop_style.dart';

/// Delayed, dismissible artwork preview; no unverified trailer URL or autoplay.
class DesktopPoster extends StatefulWidget{
  final Movie movie;
  final bool saved;
  final VoidCallback onOpen,onSave;
  final Widget? providerBadge;
  final VoidCallback? onRemoveHistory;
  final double? watchProgress;
  final int? rank;
  const DesktopPoster({super.key,required this.movie,required this.saved,required this.onOpen,required this.onSave,
    this.providerBadge,this.onRemoveHistory,this.watchProgress,this.rank});
  static VoidCallback? _dismiss;
  static bool get hasPreview=>_dismiss!=null;
  static void dismissPreview()=>_dismiss?.call();
  @override State<DesktopPoster> createState()=>_DesktopPosterState();
}
class _DesktopPosterState extends State<DesktopPoster>{
  bool hovered=false,focused=false;
  Timer? showTimer,hideTimer;
  OverlayEntry? entry;
  final anchor=GlobalKey();
  final focus=FocusNode();

  void hide(){
    showTimer?.cancel();hideTimer?.cancel();
    if(entry!=null){entry!.remove();entry!.dispose();entry=null;DesktopPoster._dismiss=null;}
  }
  void delayedHide(){
    showTimer?.cancel();hideTimer?.cancel();
    hideTimer=Timer(const Duration(milliseconds:220),hide);
  }
  void enter(){
    hideTimer?.cancel();
    showTimer?.cancel();
    if(!MediaQuery.disableAnimationsOf(context))showTimer=Timer(const Duration(milliseconds:450),show);
  }
  void show(){
    if(!mounted||entry!=null)return;
    final box=anchor.currentContext?.findRenderObject();
    final overlay=Overlay.of(context,rootOverlay:true);
    final overlayBox=overlay.context.findRenderObject();
    if(box is! RenderBox||overlayBox is! RenderBox||!box.hasSize||!overlayBox.hasSize)return;
    DesktopPoster.dismissPreview();
    final pos=box.localToGlobal(Offset.zero,ancestor:overlayBox);
    final size=overlayBox.size;
    if(size.width<420||size.height<380)return;
    final width=(size.width-80).clamp(260.0,360.0).toDouble();
    final left=(pos.dx-(width-box.size.width)/2).clamp(DesktopStyle.railWidth,size.width-width-12).toDouble();
    final top=pos.dy.clamp(8.0,(size.height-430).clamp(8.0,size.height).toDouble()).toDouble();
    entry=OverlayEntry(builder:(ctx)=>Positioned(left:left,top:top,width:width,
      child:MouseRegion(onEnter:(_)=>hideTimer?.cancel(),onExit:(_)=>delayedHide(),
        child:Material(color:DesktopStyle.panel,elevation:16,borderRadius:BorderRadius.circular(DesktopStyle.radius),
          clipBehavior:Clip.antiAlias,child:ConstrainedBox(constraints:BoxConstraints(maxHeight:size.height-top-8),child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            AspectRatio(aspectRatio:16/9,child:Stack(fit:StackFit.expand,children:[
              CinemaArt(widget.movie.art,cacheWidth:720),
              const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
                begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.transparent,DesktopStyle.scrim]))),
              Positioned(right:4,top:4,child:IconButton(tooltip:'Close preview',onPressed:hide,
                icon:const Icon(Icons.close,size:18))),
              Positioned(left:12,right:12,bottom:12,child:Text(widget.movie.title,
                maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:19))),
            ])),
            Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(children:[
                Expanded(child:FilledButton.icon(onPressed:(){hide();widget.onOpen();},
                  icon:const Icon(Icons.info_outline,size:16),label:const Text('View details'))),
                IconButton(tooltip:widget.saved?'Remove from My List':'Add to My List',
                  onPressed:(){hide();widget.onSave();},icon:Icon(widget.saved?Icons.bookmark:Icons.bookmark_border)),
              ]),
              const SizedBox(height:8),
              Text(widget.movie.metadata,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:DesktopStyle.muted,fontSize:13)),
              if(widget.movie.description.isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),
                child:Text(widget.movie.description,maxLines:3,overflow:TextOverflow.ellipsis,
                  style:const TextStyle(fontSize:13,height:1.5))),
            ])),
          ])))))));
    DesktopPoster._dismiss=hide;
    overlay.insert(entry!);
  }
  @override void dispose(){hide();focus.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final active=hovered||focused;
    return MouseRegion(cursor:SystemMouseCursors.click,
      onEnter:(_){setState(()=>hovered=true);enter();},
      onExit:(_){setState(()=>hovered=false);delayedHide();},
      child:FocusableActionDetector(focusNode:focus,onFocusChange:(value)=>setState(()=>focused=value),
        shortcuts:const {SingleActivator(LogicalKeyboardKey.enter):ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space):ActivateIntent()},
        actions:{ActivateIntent:CallbackAction<ActivateIntent>(onInvoke:(_){hide();widget.onOpen();return null;})},
        child:Semantics(button:true,label:widget.movie.title,child:GestureDetector(
          onTap:(){hide();widget.onOpen();},child:Column(key:anchor,crossAxisAlignment:CrossAxisAlignment.start,children:[
            Expanded(child:Stack(fit:StackFit.expand,children:[
              AnimatedContainer(duration:DesktopStyle.motion(context,140),
                decoration:BoxDecoration(borderRadius:BorderRadius.circular(DesktopStyle.radius),
                  border:Border.all(color:active?DesktopStyle.accent:Colors.transparent,width:1.5)),
                child:ClipRRect(borderRadius:BorderRadius.circular(DesktopStyle.radius-1),
                  child:CinemaArt(widget.movie.poster,cacheWidth:500))),
              if(widget.providerBadge!=null)Positioned(top:6,right:6,child:widget.providerBadge!),
              if(active||widget.saved)Positioned(top:3,left:3,child:IconButton(tooltip:widget.saved?'Remove from My List':'Add to My List',
                  onPressed:(){hide();widget.onSave();},iconSize:18,
                  style:IconButton.styleFrom(backgroundColor:DesktopStyle.scrim),
                  icon:Icon(widget.saved?Icons.bookmark:Icons.bookmark_border,color:widget.saved?DesktopStyle.accent:DesktopStyle.ink))),
              if(widget.rank!=null)Positioned(left:8,bottom:8,child:Text('#${widget.rank}',style:const TextStyle(
                fontSize:32,fontWeight:FontWeight.w800,color:Colors.white,shadows:[Shadow(color:Colors.black,blurRadius:8)]))),
              if(widget.watchProgress!=null)Positioned(left:6,right:6,bottom:6,child:ClipRRect(
                borderRadius:BorderRadius.circular(6),child:LinearProgressIndicator(value:widget.watchProgress,
                  minHeight:4,color:DesktopStyle.accent,backgroundColor:DesktopStyle.scrim))),
              if(active&&widget.onRemoveHistory!=null)Positioned(bottom:12,left:3,child:IconButton(
                tooltip:'Remove from Continue Watching',onPressed:(){hide();widget.onRemoveHistory!();},
                style:IconButton.styleFrom(backgroundColor:DesktopStyle.scrim),icon:const Icon(Icons.close,size:18))),
              if(active)Positioned(bottom:12,right:3,child:IconButton(tooltip:'Expand preview',
                onPressed:show,iconSize:18,style:IconButton.styleFrom(backgroundColor:DesktopStyle.scrim),
                icon:const Icon(Icons.open_in_full))),
            ])),
            const SizedBox(height:9),
            SizedBox(height:36,child:Text(widget.movie.title,maxLines:2,overflow:TextOverflow.ellipsis,
              style:const TextStyle(fontSize:14,fontWeight:FontWeight.w600,height:1.25))),
            Row(children:[
              const Icon(Icons.calendar_today_outlined,size:10,color:DesktopStyle.muted),
              const SizedBox(width:4),
              Expanded(child:Text(widget.movie.year,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(fontSize:12,color:DesktopStyle.muted))),
              Icon(widget.movie.episodic?Icons.tv_outlined:Icons.movie_outlined,size:11,color:DesktopStyle.muted),
              const SizedBox(width:4),
              Flexible(child:Text(widget.movie.type,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,color:DesktopStyle.muted))),
            ]),
          ])))));
  }
}

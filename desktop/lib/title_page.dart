import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/engine.dart';
import 'catalog.dart';
import 'desktop_style.dart';
import 'episode_model.dart';
import 'native_engine.dart';

class DesktopTitlePage extends StatefulWidget{
  final Movie movie;
  final bool initialSaved;
  final DesktopCatalog catalog;
  final Future<bool> Function() onSave;
  final Future<void> Function(String episode) onPlay;
  final VoidCallback onBack;
  final List<Movie> related;
  final ValueChanged<Movie> onTitle;
  const DesktopTitlePage({super.key,required this.movie,required this.initialSaved,
    required this.catalog,required this.onSave,required this.onPlay,required this.onBack,
    required this.related,required this.onTitle});
  @override State<DesktopTitlePage> createState()=>_DesktopTitlePageState();
}
class _DesktopTitlePageState extends State<DesktopTitlePage>{
  late bool saved=widget.initialSaved;
  late Future<List<DesktopEpisode>> episodes=loadEpisodes();
  int? season;
  late String tab=widget.movie.episodic?'Episodes':'Overview';
  bool saving=false;
  Future<List<DesktopEpisode>> loadEpisodes()async{
    final catalog=widget.catalog;
    if(widget.movie.episodic&&catalog is CinemetaDesktopCatalog)return catalog.episodes(widget.movie);
    return [];
  }
  Future<void> save()async{
    if(saving)return;
    setState(()=>saving=true);
    try{final value=await widget.onSave();if(mounted)setState(()=>saved=value);}
    finally{if(mounted)setState(()=>saving=false);}
  }
  Future<void> cover()async{
    await showGeneralDialog<void>(context:context,barrierDismissible:true,
      barrierLabel:'Close artwork',barrierColor:DesktopStyle.scrim,
      transitionDuration:DesktopStyle.motion(context),
      pageBuilder:(context,_,__)=>Stack(fit:StackFit.expand,children:[
        IgnorePointer(child:BackdropFilter(filter:ui.ImageFilter.blur(sigmaX:8,sigmaY:8),
          child:const ColoredBox(color:Colors.transparent))),
        GestureDetector(onTap:()=>Navigator.pop(context),child:const ColoredBox(color:Colors.transparent)),
        Center(child:Material(color:DesktopStyle.panel,child:ConstrainedBox(
          constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(context).width*.65,
            maxHeight:MediaQuery.sizeOf(context).height*.84),
          child:AspectRatio(aspectRatio:2/3,child:CinemaArt(widget.movie.poster,fit:BoxFit.contain,cacheWidth:900))))),
        Positioned(top:20,right:20,child:Material(color:DesktopStyle.panel,shape:const CircleBorder(),
          child:IconButton(tooltip:'Close artwork',onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close)))),
      ]),
      transitionBuilder:(context,animation,_,child)=>FadeTransition(opacity:animation,child:child));
  }
  Widget header(BuildContext context,double width){
    final m=widget.movie,compact=width<700;
    return SizedBox(height:compact?360:width>1500?540:440,child:Stack(fit:StackFit.expand,children:[
      CinemaArt(m.art,cacheWidth:1920),
      const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
        begin:Alignment.topCenter,end:Alignment.bottomCenter,stops:[0,.40,.8,1],
        colors:[Color(0x22000000),Colors.transparent,Color(0xD0080808),DesktopStyle.canvas]))),
      Positioned(left:20,top:16,child:IconButton(tooltip:'Back to library',onPressed:widget.onBack,
        style:IconButton.styleFrom(backgroundColor:DesktopStyle.scrim),icon:const Icon(Icons.arrow_back))),
      Positioned(left:24,right:24,bottom:0,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
        SizedBox(width:compact?136:200,child:AspectRatio(aspectRatio:2/3,
          child:InkWell(onTap:cover,borderRadius:BorderRadius.circular(DesktopStyle.radius),
            child:ClipRRect(borderRadius:BorderRadius.circular(DesktopStyle.radius),child:CinemaArt(m.poster,cacheWidth:480))))),
        const SizedBox(width:18),
        Expanded(child:Padding(padding:const EdgeInsets.only(bottom:8),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            Text(m.title,maxLines:3,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:compact?32:48,fontWeight:FontWeight.w800,height:1.12)),
            const SizedBox(height:12),
            Wrap(spacing:6,runSpacing:5,children:[
              for(final tag in [m.type,m.year,m.runtime,if(m.rating.isNotEmpty)'IMDb ${m.rating}'].where((x)=>x.isNotEmpty))
                DesktopTag(tag,highlighted:true),
            ]),
          ]))),
      ])),
    ]));
  }
  Widget episodeBody(bool available)=>FutureBuilder<List<DesktopEpisode>>(future:episodes,builder:(context,snapshot){
    if(snapshot.connectionState!=ConnectionState.done)return const Column(children:[
      DesktopSkeleton(height:110),SizedBox(height:12),DesktopSkeleton(height:110)]);
    if(snapshot.hasError)return Row(children:[
      const Expanded(child:Text('Could not load episodes.')),
      TextButton(onPressed:()=>setState(()=>episodes=loadEpisodes()),child:const Text('Retry')),
    ]);
    final all=snapshot.data??[];
    if(all.isEmpty)return const Text('No episode information available.');
    final seasons=all.map((e)=>e.season).toSet().toList();
    final selected=seasons.contains(season)?season!:seasons.first;
    final shown=all.where((e)=>e.season==selected);
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      DropdownButton<int>(value:selected,items:seasons.map((s)=>DropdownMenuItem(
        value:s,child:Text('Season $s'))).toList(),onChanged:(s)=>setState(()=>season=s)),
      const SizedBox(height:12),
      LayoutBuilder(builder:(context,box){
        final width=box.maxWidth>=900?(box.maxWidth-14)/2:box.maxWidth;
        return Wrap(spacing:14,runSpacing:12,children:[for(final e in shown)SizedBox(width:width,
          child:Material(color:DesktopStyle.panel,borderRadius:BorderRadius.circular(DesktopStyle.radius),
            child:InkWell(onTap:available?()=>unawaited(widget.onPlay(e.id)):null,
              child:Row(children:[
                SizedBox(width:width<400?120:182,child:AspectRatio(aspectRatio:16/9,
                  child:Stack(fit:StackFit.expand,children:[
                    CinemaArt(e.thumbnail.isNotEmpty?e.thumbnail:widget.movie.art,cacheWidth:360),
                    Positioned(left:5,bottom:5,child:DesktopTag('Episode ${e.number}')),
                  ]))),
                const SizedBox(width:12),
                Expanded(child:Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Column(
                  crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(e.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:15)),
                    if(e.description.isNotEmpty)Padding(padding:const EdgeInsets.only(top:6),child:Text(e.description,
                      maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,color:DesktopStyle.muted))),
                  ]))),
                IconButton(tooltip:'Play episode ${e.number}',onPressed:available?()=>unawaited(widget.onPlay(e.id)):null,
                  icon:const Icon(Icons.play_circle_outline)),
              ])))),
        ]);
      }),
    ]);
  });
  @override Widget build(BuildContext context){
    final m=widget.movie,available=DesktopNativeEngine.available;
    final tabs=[if(m.episodic)'Episodes','Overview','More like this'];
    return LayoutBuilder(builder:(context,box)=>ListView(children:[
      header(context,box.maxWidth),
      Padding(padding:const EdgeInsets.fromLTRB(24,14,24,24),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
            if(!m.episodic)FilledButton.icon(onPressed:available?()=>unawaited(widget.onPlay('')):null,
              icon:const Icon(Icons.play_arrow_rounded),label:const Text('Watch now')),
            if(m.episodic)FilledButton.icon(onPressed:()=>setState(()=>tab='Episodes'),
              icon:const Icon(Icons.list),label:const Text('Browse episodes')),
            OutlinedButton.icon(onPressed:saving?null:()=>unawaited(save()),
              icon:Icon(saved?Icons.bookmark:Icons.bookmark_border),label:Text(saved?'In My List':'Add to My List')),
            IconButton(tooltip:'View cover',onPressed:cover,icon:const Icon(Icons.image_outlined)),
          ]),
          if(!available)const Padding(padding:EdgeInsets.only(top:8),child:Text('Online playback requires the native desktop engine.',
            style:TextStyle(fontSize:11,color:DesktopStyle.muted))),
          const SizedBox(height:12),
          Wrap(spacing:6,runSpacing:6,children:[for(final g in m.genre.split(',').map((s)=>s.trim()).where((s)=>s.isNotEmpty))DesktopTag(g)]),
          const SizedBox(height:18),
          Wrap(spacing:4,runSpacing:4,children:[for(final t in tabs)TextButton(
            style:TextButton.styleFrom(backgroundColor:tab==t?DesktopStyle.accent:DesktopStyle.control,
              foregroundColor:tab==t?DesktopStyle.canvas:DesktopStyle.muted,
              shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(4))),
            onPressed:()=>setState(()=>tab=t),child:Text(t))]),
          const SizedBox(height:16),
          if(tab=='Episodes')episodeBody(available)
          else if(tab=='Overview')ConstrainedBox(constraints:const BoxConstraints(maxWidth:850),child:Text(
            m.description.isEmpty?'No description available.':m.description,
            style:const TextStyle(fontSize:16,height:1.7)))
          else if(widget.related.isEmpty)const Text('No matching titles in the loaded catalog.')
          else Wrap(spacing:14,runSpacing:16,children:[
            for(final related in widget.related.take(12))SizedBox(width:DesktopStyle.posterWidth,child:InkWell(
              onTap:()=>widget.onTitle(related),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                AspectRatio(aspectRatio:2/3,child:ClipRRect(borderRadius:BorderRadius.circular(4),child:CinemaArt(related.poster))),
                const SizedBox(height:6),Text(related.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14)),
              ]))),
          ]),
        ],
      )),
    ]));
  }
}

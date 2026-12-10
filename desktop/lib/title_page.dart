import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:ismegg/next_episode.dart';
import 'package:ismegg/source_availability.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/offline_downloads.dart';
import 'package:ismegg/offline_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog.dart';
import 'cinema_scene.dart';
import 'desktop_style.dart';
import 'episode_model.dart';
import 'title_history.dart';
import 'library_store.dart';

class DesktopTitlePage extends StatefulWidget {
  final Movie movie;
  final SharedPreferences prefs;
  final DesktopLibrary? library;
  final OfflineDownloads? downloads;
  final bool initialSaved,playbackAvailable;
  final DesktopCatalog catalog;
  final Future<bool> Function() onSave;
  final Future<void> Function(String episode) onPlay;
  final Future<String> Function(String episode)? availabilityCheck;
  final VoidCallback onBack;
  final List<Movie> related;
  final String relatedHeading;
  final Widget Function(Movie) relatedPoster;
  const DesktopTitlePage({super.key,required this.movie,required this.prefs,this.library,this.downloads,
    required this.initialSaved,required this.playbackAvailable,required this.catalog,
    required this.onSave,required this.onPlay,required this.onBack,this.availabilityCheck,
    required this.related,required this.relatedPoster,this.relatedHeading='More like this'});
  @override State<DesktopTitlePage> createState()=>_DesktopTitlePageState();
}

class _DesktopTitlePageState extends State<DesktopTitlePage> {
  late bool saved=widget.initialSaved;
  late Future<List<DesktopEpisode>> episodes=loadEpisodes();
  final episodeAnchor=GlobalKey();
  final _availabilityIndicatorKey=GlobalKey();
  int? season;
  bool saving=false,launching=false;

  Future<List<DesktopEpisode>> loadEpisodes() async {
    final catalog=widget.catalog;
    if(widget.movie.episodic&&catalog is CinemetaDesktopCatalog){
      final rows=await catalog.episodes(widget.movie);
      final seen=<String>{};
      return rows.where((e)=>seen.add(e.id)).toList();
    }
    return [];
  }
  String get lastEpisode=>(widget.library??DesktopLibrary.legacy(widget.prefs)).getString('desktop.lastEpisode.${widget.movie.id}')??'';
  DesktopWatchProgress progress([String episode=''])=>
    DesktopWatchProgress.read(widget.prefs,widget.movie.id,episode,library:widget.library);
  DesktopEpisode? preferredEpisode(List<DesktopEpisode> all){
    for(final e in all){if(e.id==lastEpisode)return e;}
    for(final e in all){if(e.season>0)return e;}
    return all.isEmpty?null:all.first;
  }
  Future<void> play(String episode)async{
    if(!widget.playbackAvailable||launching||widget.movie.comingSoonAt(DateTime.now()))return;
    if(episode.isNotEmpty){
      final rows=await episodes;
      final selected=rows.where((e)=>e.id==episode).firstOrNull;
      if(!mounted||launching||selected==null||!airDateHasPassed(selected.airDate,DateTime.now()))return;
    }
    setState(()=>launching=true);
    try{await widget.onPlay(episode);}
    finally{if(mounted)setState(()=>launching=false);}
  }
  Future<void> save()async{
    if(saving)return;
    setState(()=>saving=true);
    try{final value=await widget.onSave();if(mounted)setState(()=>saved=value);}
    finally{if(mounted)setState(()=>saving=false);}
  }
  void browseEpisodes(){
    final anchor=episodeAnchor.currentContext;
    if(anchor!=null)unawaited(Scrollable.ensureVisible(anchor,
      duration:DesktopStyle.motion(context,280),curve:Curves.easeOutCubic));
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

  Widget progressLine(DesktopWatchProgress value,{bool episode=false}){
    if(!value.started)return const SizedBox.shrink();
    final fraction=value.fraction;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(fraction!=null)...[
        ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(
          value:fraction,minHeight:4,backgroundColor:DesktopStyle.line,color:DesktopStyle.accent)),
        const SizedBox(height:6),
      ],
      Text(episode?'Resume at ${value.elapsed}':'Continue from ${value.elapsed}',
        style:const TextStyle(fontSize:12,color:DesktopStyle.accent,fontWeight:FontWeight.w500)),
    ]);
  }

  Widget hero(BuildContext context,double width,List<DesktopEpisode> all){
    final m=widget.movie;
    final compact=width<800;
    final gutter=width<500?20.0:width<1000?28.0:44.0;
    final showPoster=width>=800;
    final coverWidth=(width*.20).clamp(210.0,300.0).toDouble();
    final selected=preferredEpisode(all);
    final availabilityCheck=widget.availabilityCheck;
    final isSeries=m.episodic;
    final history=progress(selected?.id??'');
    final continuing=isSeries&&selected!=null&&selected.id==lastEpisode;
    final canPlay=widget.playbackAvailable&&!launching&&!m.comingSoonAt(DateTime.now())&&
        (selected==null||airDateHasPassed(selected.airDate,DateTime.now()));
    final catalog=widget.catalog;
    final logo=catalog is CinemetaDesktopCatalog?catalog.logoFor(m):'';
    final actionLabel=isSeries
      ?selected==null?'Browse episodes':history.started?'Resume S${selected.season} E${selected.number}':
        continuing?'Continue S${selected.season} E${selected.number}':'Play S${selected.season} E${selected.number}'
      :history.started?'Resume':'Watch now';
    final facts=[m.year,m.type,m.runtime,if(m.rating.isNotEmpty)'IMDb ${m.rating}']
      .where((s)=>s.trim().isNotEmpty);
    final details=Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
      Text(isSeries?'SERIES':'MOVIE',style:const TextStyle(fontSize:13,fontWeight:FontWeight.w700,
        letterSpacing:2.8,color:DesktopStyle.accent)),
      const SizedBox(height:12),
      if(logo.isNotEmpty)DesktopTitleLogo(title:m.title,url:logo,
        width:compact?420:600,height:compact?96:136)
      else Text(m.title,key:const ValueKey('title-heading'),maxLines:4,overflow:TextOverflow.ellipsis,
        style:TextStyle(fontSize:width<500?34:compact?42:60,fontWeight:FontWeight.w800,
          height:1.08,letterSpacing:-1.5,shadows:const [Shadow(color:Colors.black,blurRadius:18)])),
      const SizedBox(height:16),
      Wrap(spacing:9,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        for(final fact in facts)DesktopTag(fact,highlighted:fact.startsWith('IMDb')),
      ]),
      if(m.genre.trim().isNotEmpty)...[
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:6,children:[
          for(final genre in m.genre.split(',').map((s)=>s.trim()).where((s)=>s.isNotEmpty))DesktopTag(genre),
        ]),
      ],
      const SizedBox(height:20),
      Text(m.description.isEmpty?'No description available.':m.description,
        style:TextStyle(fontSize:compact?15:17,height:1.65,color:DesktopStyle.ink)),
      if(history.started)...[
        const SizedBox(height:16),
        ConstrainedBox(constraints:const BoxConstraints(maxWidth:340),child:progressLine(history)),
      ],
      const SizedBox(height:24),
      Wrap(spacing:12,runSpacing:12,crossAxisAlignment:WrapCrossAlignment.center,children:[
        FilledButton.icon(
          style:FilledButton.styleFrom(minimumSize:const Size(180,54),
            padding:const EdgeInsets.symmetric(horizontal:24,vertical:14),
            textStyle:const TextStyle(fontSize:16,fontWeight:FontWeight.w600)),
          onPressed:isSeries&&selected==null?browseEpisodes:canPlay?()=>unawaited(play(selected?.id??'')):null,
          icon:Icon(isSeries&&selected==null?Icons.list:Icons.play_arrow_rounded,size:26),
          label:Text(actionLabel)),
        if(widget.downloads!=null)OutlinedButton.icon(
          style:OutlinedButton.styleFrom(minimumSize:const Size(0,54)),
          onPressed:canPlay&&(!isSeries||selected!=null)?()=>unawaited(confirmOfflineDownload(context,widget.downloads!,m,episode:selected?.id??'')):null,
          icon:const Icon(Icons.download_outlined),label:const Text('Download')),
        OutlinedButton.icon(
          style:OutlinedButton.styleFrom(minimumSize:const Size(0,54),
            backgroundColor:DesktopStyle.scrim,side:const BorderSide(color:DesktopStyle.muted)),
          onPressed:saving?null:()=>unawaited(save()),
          icon:Icon(saved?Icons.bookmark:Icons.bookmark_border,color:saved?DesktopStyle.accent:null),
          label:Text(saved?'In My List':'Add to My List')),
        if(isSeries&&selected!=null)TextButton.icon(onPressed:browseEpisodes,
          icon:const Icon(Icons.list),label:const Text('Browse episodes')),
        if(!showPoster&&m.poster.isNotEmpty)IconButton(tooltip:'View cover',onPressed:cover,
          icon:const Icon(Icons.image_outlined)),
      ]),
      if(availabilityCheck!=null&&widget.playbackAvailable&&(!isSeries||selected!=null))
        Padding(padding:const EdgeInsets.only(top:5),child:SourceAvailabilityIndicator(
          key:_availabilityIndicatorKey,mediaKey:'${m.id}:${selected?.id??""}',lookup:()=>availabilityCheck(selected?.id??''),
          comingSoon:m.comingSoonAt(DateTime.now())||(selected!=null&&!airDateHasPassed(selected.airDate,DateTime.now())))),
      if(!widget.playbackAvailable)const Padding(padding:EdgeInsets.only(top:12),
        child:Text('Online playback requires the native desktop engine.',
          style:TextStyle(fontSize:13,color:DesktopStyle.muted))),
    ]);
    return Stack(children:[
      Positioned.fill(child:IgnorePointer(child:Stack(fit:StackFit.expand,children:[
        if(m.backdrop.isNotEmpty)CinemaArt(m.backdrop,cacheWidth:1920)
        else const ColoredBox(color:DesktopStyle.panel),
        DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
          begin:Alignment.centerLeft,end:Alignment.centerRight,
          stops:const [0,.47,1],
          colors:[DesktopStyle.canvas.withValues(alpha:.96),
            DesktopStyle.canvas.withValues(alpha:compact ? .84 : .66),
            DesktopStyle.canvas.withValues(alpha:compact ? .60 : .14)]))),
        const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
          begin:Alignment.topCenter,end:Alignment.bottomCenter,
          stops:[0,.5,.83,1],colors:[Color(0x380D0D0F),Color(0x100D0D0F),Color(0xB00D0D0F),DesktopStyle.canvas]))),
      ]))),
      Padding(padding:EdgeInsets.fromLTRB(gutter,18,gutter,32),child:ConstrainedBox(
        constraints:BoxConstraints(minHeight:compact?370:(width*.39).clamp(450.0,640.0).toDouble()),
        child:Column(mainAxisSize:MainAxisSize.min,mainAxisAlignment:MainAxisAlignment.spaceBetween,
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            TextButton.icon(
              key:const ValueKey('title-back'),onPressed:widget.onBack,
              style:TextButton.styleFrom(foregroundColor:DesktopStyle.ink,backgroundColor:DesktopStyle.scrim,
                padding:const EdgeInsets.symmetric(horizontal:14,vertical:10)),
              icon:const Icon(Icons.arrow_back_rounded,size:20),
              label:const Text('Back to library')),
            const SizedBox(height:34),
            if(showPoster)Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
              Expanded(child:Align(alignment:Alignment.bottomLeft,child:ConstrainedBox(
                constraints:const BoxConstraints(maxWidth:820),child:details))),
              const SizedBox(width:32),
              SizedBox(width:coverWidth,child:AspectRatio(aspectRatio:2/3,
                child:Material(color:DesktopStyle.panel,elevation:16,borderRadius:BorderRadius.circular(14),
                  clipBehavior:Clip.antiAlias,child:Tooltip(message:'View cover',child:InkWell(
                    onTap:cover,child:CinemaArt(m.poster,cacheWidth:750)))))),
            ])else details,
          ]))),
    ]);
  }

  Widget episodeCard(DesktopEpisode e,double width){
    final history=progress(e.id);
    final canPlay=widget.playbackAvailable&&!launching;
    final current=e.id==lastEpisode;
    final artWidth=width<460?110.0:width<650?156.0:190.0;
    return Material(color:current?DesktopStyle.accent.withValues(alpha:.08):DesktopStyle.panel,
      borderRadius:BorderRadius.circular(12),clipBehavior:Clip.antiAlias,
      child:InkWell(onTap:canPlay?()=>unawaited(play(e.id)):null,
        child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
          SizedBox(width:artWidth,child:AspectRatio(aspectRatio:16/9,child:ClipRRect(
            borderRadius:BorderRadius.circular(8),child:Stack(fit:StackFit.expand,children:[
              CinemaArt(e.thumbnail.isNotEmpty?e.thumbnail:widget.movie.art,cacheWidth:640),
              const ColoredBox(color:Color(0x18000000)),
              Positioned(left:6,bottom:6,child:DesktopTag('E${e.number}')),
            ])))),
          const SizedBox(width:16),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            if(current)Padding(padding:const EdgeInsets.only(bottom:4),child:Text(history.started?'CONTINUE WATCHING':'UP NEXT',
              style:const TextStyle(fontSize:10,fontWeight:FontWeight.w700,letterSpacing:1.4,color:DesktopStyle.accent))),
            Text('${e.number}. ${e.title}',maxLines:2,overflow:TextOverflow.ellipsis,
              style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600)),
            if(e.description.isNotEmpty)...[
              const SizedBox(height:5),
              Text(e.description,maxLines:width<460?2:3,overflow:TextOverflow.ellipsis,
                style:const TextStyle(fontSize:13,height:1.5,color:DesktopStyle.muted)),
            ],
            if(history.started)...[
              const SizedBox(height:10),
              progressLine(history,episode:true),
            ],
          ])),
          if(width>=360)Padding(padding:const EdgeInsets.only(left:10),child:IconButton(
            tooltip:'Play episode ${e.number}',onPressed:canPlay?()=>unawaited(play(e.id)):null,
            icon:const Icon(Icons.play_circle_outline,size:30))),
        ]))));
  }
  Widget episodeSection(AsyncSnapshot<List<DesktopEpisode>> snapshot,double width){
    final all=snapshot.data??[];
    final seasons=all.map((e)=>e.season).toSet().toList()..sort();
    final preferred=preferredEpisode(all);
    final active=seasons.contains(season)?season:preferred?.season;
    final shown=all.where((e)=>e.season==active).toList();
    return Padding(key:episodeAnchor,padding:EdgeInsets.fromLTRB(width<500?20:44,16,width<500?20:44,32),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Wrap(spacing:20,runSpacing:12,crossAxisAlignment:WrapCrossAlignment.center,children:[
          const Text('Episodes',style:TextStyle(fontSize:26,fontWeight:FontWeight.w700)),
          if(seasons.isNotEmpty&&active!=null)DropdownButton<int>(
            value:active,borderRadius:BorderRadius.circular(10),
            items:[for(final s in seasons)DropdownMenuItem(value:s,child:Text(s==0?'Specials':'Season $s'))],
            onChanged:(s)=>setState(()=>season=s)),
          if(widget.downloads!=null&&widget.playbackAvailable&&shown.isNotEmpty)
            TextButton.icon(onPressed:shown.any((e)=>airDateHasPassed(e.airDate,DateTime.now()))?()=>unawaited(confirmOfflineBatch(context,widget.downloads!,[
              for(final e in shown)if(airDateHasPassed(e.airDate,DateTime.now()))(widget.movie,e.id,'Episode ${e.number}: ${e.title}')
            ])):null,icon:const Icon(Icons.download_outlined),label:const Text('Download episodes')),
          if(shown.isNotEmpty)Text('${shown.length} episode${shown.length==1?'':'s'}',
            style:const TextStyle(color:DesktopStyle.muted,fontSize:13)),
        ]),
        const SizedBox(height:18),
        if(snapshot.connectionState!=ConnectionState.done)...[
          const DesktopSkeleton(height:118,width:double.infinity),
          const SizedBox(height:12),
          const DesktopSkeleton(height:118,width:double.infinity),
        ]else if(snapshot.hasError)Row(children:[
          const Expanded(child:Text('Could not load episodes.')),
          TextButton(onPressed:()=>setState(()=>episodes=loadEpisodes()),child:const Text('Retry')),
        ])else if(shown.isEmpty)const Text('No episode information available.')
        else LayoutBuilder(builder:(context,box){
          final columns=box.maxWidth>=1150?2:1;
          final cardWidth=(box.maxWidth-(columns-1)*16)/columns;
          return Wrap(spacing:16,runSpacing:14,children:[
            for(final e in shown)SizedBox(width:cardWidth,child:episodeCard(e,cardWidth)),
          ]);
        }),
      ]));
  }

  @override Widget build(BuildContext context)=>FutureBuilder<List<DesktopEpisode>>(
    future:episodes,builder:(context,snapshot)=>LayoutBuilder(builder:(context,box){
      final width=box.maxWidth;
      final all=snapshot.data??[];
      return SingleChildScrollView(key:PageStorageKey('title:${widget.movie.id}'),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        hero(context,width,all),
        if(widget.movie.episodic)episodeSection(snapshot,width),
        if(widget.related.isNotEmpty)CinemaShelf(title:widget.relatedHeading,movies:widget.related.take(18).toList(),
          poster:widget.relatedPoster,leftInset:width<500?20:44)
        else Padding(padding:EdgeInsets.fromLTRB(width<500?20:44,16,24,32),child:const Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('More like this',style:TextStyle(fontSize:22,fontWeight:FontWeight.w700)),
            SizedBox(height:12),Text('No matching titles in the loaded catalog.',
              style:TextStyle(color:DesktopStyle.muted)),
          ])),
        const SizedBox(height:24),
      ]));
    }));
}

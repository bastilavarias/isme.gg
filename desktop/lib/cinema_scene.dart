import 'package:flutter/material.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/engine.dart';
import 'desktop_style.dart';

/// The reference puts the artwork above all chrome, with two groups at the foot.
class CinemaScene extends StatelessWidget{
  final Movie movie;
  final VoidCallback onDetails,onSave;
  final VoidCallback? onPlay;
  final bool saved;
  final Widget? footer;
  final double height;
  const CinemaScene({super.key,required this.movie,required this.onDetails,
    required this.onSave,required this.saved,this.onPlay,this.footer,this.height=460});
  @override Widget build(BuildContext context)=>SizedBox(height:height,child:Stack(
    fit:StackFit.expand,children:[
      AnimatedSwitcher(duration:DesktopStyle.motion(context,300),
        layoutBuilder:(current,previous)=>Stack(fit:StackFit.expand,children:[
          ...previous,if(current!=null)current]),
        child:CinemaArt(movie.art,key:ValueKey(movie.id),cacheWidth:1920)),
      const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
        begin:Alignment.topCenter,end:Alignment.bottomCenter,stops:[0,.40,.72,1],
        colors:[Color(0x22000000),Colors.transparent,Color(0x88080808),DesktopStyle.canvas]))),
      const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
        begin:Alignment.centerLeft,end:Alignment.centerRight,
        colors:[Color(0x44080808),Colors.transparent,Color(0x22080808)]))),
      LayoutBuilder(builder:(context,box){
        final compact=box.maxWidth<780;
        final tags=[movie.year,movie.type,movie.runtime,if(movie.rating.isNotEmpty)'IMDb ${movie.rating}']
          .where((s)=>s.isNotEmpty).toList();
        final left=Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(movie.title,maxLines:3,overflow:TextOverflow.ellipsis,
            style:TextStyle(fontSize:compact?32:box.maxWidth>1600?60:46,
              height:1.04,fontWeight:FontWeight.w800,shadows:const [Shadow(color:Colors.black,blurRadius:18)])),
          const SizedBox(height:14),
          Wrap(spacing:6,runSpacing:5,children:[for(final tag in tags)DesktopTag(tag,highlighted:true)]),
          const SizedBox(height:16),
          Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
            FilledButton.icon(onPressed:onPlay??onDetails,
              icon:Icon(onPlay==null?Icons.info_outline:Icons.play_arrow_rounded,size:18),
              label:Text(onPlay==null?'View details':'Watch now')),
            IconButton(tooltip:saved?'Remove from My List':'Add to My List',onPressed:onSave,
              icon:Icon(saved?Icons.bookmark:Icons.bookmark_border,color:saved?DesktopStyle.accent:DesktopStyle.ink)),
            if(onPlay!=null)IconButton(tooltip:'View details',onPressed:onDetails,icon:const Icon(Icons.info_outline)),
          ]),
        ]);
        final right=Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.end,children:[
          if(movie.description.isNotEmpty)Text(movie.description,maxLines:compact?2:4,
            overflow:TextOverflow.ellipsis,textAlign:compact?TextAlign.left:TextAlign.right,
            style:const TextStyle(fontSize:12,height:1.65,shadows:[Shadow(color:Colors.black,blurRadius:8)])),
          const SizedBox(height:8),
          Wrap(alignment:compact?WrapAlignment.start:WrapAlignment.end,spacing:6,runSpacing:5,
            children:[for(final tag in movie.genre.split(',').map((x)=>x.trim()).where((x)=>x.isNotEmpty))DesktopTag(tag,highlighted:true)]),
        ]);
        return Align(alignment:Alignment.bottomCenter,child:Padding(
          padding:const EdgeInsets.fromLTRB(24,20,24,8),child:Column(mainAxisSize:MainAxisSize.min,children:[
            if(compact)Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              left,const SizedBox(height:10),Align(alignment:Alignment.centerLeft,child:right),
            ])else Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
              Expanded(flex:6,child:left),const SizedBox(width:28),
              Expanded(flex:4,child:right),
            ]),
            if(footer!=null)Center(child:footer!),
          ]),
        ));
      }),
    ]));
}

class CinemaShelf extends StatefulWidget{
  final String title;
  final List<Movie> movies;
  final Widget Function(Movie) poster;
  final VoidCallback? onMore;
  const CinemaShelf({super.key,required this.title,required this.movies,required this.poster,this.onMore});
  @override State<CinemaShelf> createState()=>_CinemaShelfState();
}
class _CinemaShelfState extends State<CinemaShelf>{
  final scroll=ScrollController();
  void move(int direction){
    if(!scroll.hasClients)return;
    final next=(scroll.offset+direction*scroll.position.viewportDimension*.83)
      .clamp(0.0,scroll.position.maxScrollExtent).toDouble();
    if(MediaQuery.disableAnimationsOf(context)){scroll.jumpTo(next);}
    else{scroll.animateTo(next,duration:DesktopStyle.motion(context,240),curve:Curves.easeOutCubic);}
  }
  @override void dispose(){scroll.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    if(widget.movies.isEmpty)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.fromLTRB(24,4,20,22),
      child:LayoutBuilder(builder:(context,box){
        // Stable poster width: a larger viewport reveals more titles rather than scaling them indefinitely.
        const width=154.0;
        final canScroll=widget.movies.length*(width+14)>box.maxWidth;
        return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Expanded(child:Text(widget.title,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600))),
            if(widget.onMore!=null)TextButton(onPressed:widget.onMore,child:const Text('View more',style:TextStyle(fontSize:11))),
            if(canScroll)...[
              IconButton(tooltip:'Previous titles',onPressed:()=>move(-1),iconSize:18,icon:const Icon(Icons.chevron_left)),
              IconButton(tooltip:'More titles',onPressed:()=>move(1),iconSize:18,icon:const Icon(Icons.chevron_right)),
            ],
          ]),
          const SizedBox(height:5),
          SizedBox(height:width*1.5+52,child:ListView.separated(
            controller:scroll,scrollDirection:Axis.horizontal,itemCount:widget.movies.length,
            separatorBuilder:(_,__)=>const SizedBox(width:14),
            itemBuilder:(_,i)=>SizedBox(width:width,child:widget.poster(widget.movies[i])),
          )),
        ]);
      }));
  }
}

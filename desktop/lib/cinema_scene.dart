import 'package:flutter/material.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/engine.dart';
import 'desktop_style.dart';

class CinemaScene extends StatelessWidget {
  final Movie movie;
  final VoidCallback onDetails,onSave;
  final VoidCallback? onPlay;
  final bool saved;
  final Widget? footer;
  final double height,leftInset;
  final String titleLogo;
  const CinemaScene({super.key,required this.movie,required this.onDetails,
    required this.onSave,required this.saved,this.onPlay,this.footer,this.height=460,
    this.leftInset=28,this.titleLogo=''});

  @override Widget build(BuildContext context)=>SizedBox(height:height,child:Stack(
    fit:StackFit.expand,children:[
      AnimatedSwitcher(duration:DesktopStyle.motion(context,300),
        layoutBuilder:(current,previous)=>Stack(fit:StackFit.expand,children:[
          ...previous,if(current!=null)current]),
        child:CinemaArt(movie.art,key:ValueKey(movie.id),cacheWidth:1920)),
      const ColoredBox(color:Color(0x20000000)),
      const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
        begin:Alignment.centerLeft,end:Alignment.centerRight,stops:[0,.48,1],
        colors:[Color(0xEB0D0D0F),Color(0x650D0D0F),Colors.transparent]))),
      const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
        begin:Alignment.topCenter,end:Alignment.bottomCenter,stops:[0,.48,.70,.90,1],
        colors:[Color(0x18000000),Colors.transparent,Color(0x300D0D0F),Color(0xB00D0D0F),DesktopStyle.canvas]))),
      LayoutBuilder(builder:(context,box){
        final narrow=box.maxWidth<680;
        final tags=[movie.year,movie.type,movie.runtime,if(movie.rating.isNotEmpty)'IMDb ${movie.rating}']
          .where((s)=>s.isNotEmpty);
        final left=Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('FEATURED',style:TextStyle(fontSize:12,fontWeight:FontWeight.w600,letterSpacing:2.5,color:DesktopStyle.accent)),
          const SizedBox(height:12),
          DesktopTitleLogo(title:movie.title,url:titleLogo,
            width:narrow?340:box.maxWidth<1200?460:560,height:narrow?88:136),
          const SizedBox(height:10),
          Wrap(spacing:6,runSpacing:5,children:[for(final tag in tags)DesktopTag(tag,highlighted:true)]),
          if(movie.description.isNotEmpty)...[
            const SizedBox(height:14),
            Text(movie.description,maxLines:narrow?2:4,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:narrow?14:16,height:1.6,color:DesktopStyle.ink)),
          ],
          const SizedBox(height:18),
          Wrap(spacing:10,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
            SizedBox(width:192,height:48,child:FilledButton.icon(onPressed:onPlay??onDetails,
              icon:Icon(onPlay==null?Icons.info_outline:Icons.play_arrow_rounded,size:22),
              label:Text(onPlay==null?'View details':'Watch now'))),
            IconButton(tooltip:saved?'Remove from My List':'Add to My List',onPressed:onSave,iconSize:24,
              icon:Icon(saved?Icons.bookmark:Icons.bookmark_border,color:saved?DesktopStyle.accent:DesktopStyle.ink)),
            if(onPlay!=null)IconButton(tooltip:'View details',onPressed:onDetails,iconSize:24,icon:const Icon(Icons.info_outline)),
          ]),
        ]);
        return Align(alignment:Alignment.bottomLeft,child:Padding(
          padding:EdgeInsets.fromLTRB(leftInset,12,28,10),child:Column(
            mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
              ConstrainedBox(constraints:BoxConstraints(maxWidth:narrow?box.maxWidth:(box.maxWidth*.58).clamp(340.0,660.0).toDouble()),
                child:left),
              if(footer!=null)Padding(padding:const EdgeInsets.only(top:8),child:Align(alignment:Alignment.centerRight,child:footer!)),
          ]),
        ));
      }),
    ]));
}

class DesktopTitleLogo extends StatelessWidget{
  final String title,url;
  final double width,height;
  const DesktopTitleLogo({super.key,required this.title,required this.url,required this.width,required this.height});
  @override Widget build(BuildContext context){
    Widget fallback()=>Align(alignment:Alignment.bottomLeft,child:Text(title,maxLines:2,
      overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:height<90?36:56,
        fontWeight:FontWeight.w800,height:1.05,shadows:const [Shadow(color:Colors.black,blurRadius:16)])));
    return SizedBox(width:width,height:height,child:url.startsWith('https://')?
      Semantics(label:title,image:true,child:Image.network(url,fit:BoxFit.contain,alignment:Alignment.bottomLeft,
        cacheWidth:800,errorBuilder:(_,__,___)=>fallback(),
        frameBuilder:(context,child,frame,synchronous)=>synchronous||frame!=null?child:fallback())):fallback());
  }
}

class CinemaShelf extends StatefulWidget{
  final String title;
  final List<Movie> movies;
  final Widget Function(Movie) poster;
  final VoidCallback? onMore;
  final double leftInset;
  const CinemaShelf({super.key,required this.title,required this.movies,required this.poster,this.onMore,this.leftInset=28});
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
    return Padding(padding:EdgeInsets.fromLTRB(widget.leftInset,0,0,24),
      child:LayoutBuilder(builder:(context,box){
        const width=DesktopStyle.posterWidth;
        final canScroll=widget.movies.length*(width+DesktopStyle.posterGap)>box.maxWidth;
        return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Padding(padding:const EdgeInsets.only(right:24),child:Row(children:[
            Expanded(child:Text(widget.title,style:const TextStyle(fontSize:22,fontWeight:FontWeight.w700,color:DesktopStyle.ink))),
            if(widget.onMore!=null)TextButton(onPressed:widget.onMore,
              child:const Text('View more',style:TextStyle(fontSize:13,color:DesktopStyle.muted))),
            if(canScroll)...[
              IconButton(tooltip:'Previous titles',onPressed:()=>move(-1),iconSize:16,icon:const Icon(Icons.chevron_left)),
              IconButton(tooltip:'More titles',onPressed:()=>move(1),iconSize:16,icon:const Icon(Icons.chevron_right)),
            ],
          ])),
          const SizedBox(height:12),
          SizedBox(height:DesktopStyle.shelfHeight,child:ListView.separated(
            controller:scroll,scrollDirection:Axis.horizontal,itemCount:widget.movies.length,
            padding:const EdgeInsets.only(right:24),
            separatorBuilder:(_,__)=>const SizedBox(width:DesktopStyle.posterGap),
            itemBuilder:(_,i)=>SizedBox(width:width,child:widget.poster(widget.movies[i])),
          )),
        ]);
      }));
  }
}

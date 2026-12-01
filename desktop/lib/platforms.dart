import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/platform_rail.dart' show PlatformBrand;
import 'package:ismegg/platform_logos.dart';
import 'package:ismegg/platform_badge_icons.dart';
import 'desktop_style.dart';
import 'metadata.dart';

class DesktopPlatformCarousel extends StatefulWidget{
  final PlatformBrand selected;
  final List<WatchProvider> providers;
  final bool configured,loading;
  final String region;
  final ValueChanged<PlatformBrand> onSelected;
  const DesktopPlatformCarousel({super.key,required this.selected,required this.providers,
    required this.configured,required this.loading,required this.region,required this.onSelected});
  @override State<DesktopPlatformCarousel> createState()=>_DesktopPlatformCarouselState();
}
class _DesktopPlatformCarouselState extends State<DesktopPlatformCarousel>{
  final scroll=ScrollController();
  void move(double delta){
    if(!scroll.hasClients)return;
    final next=(scroll.offset+delta).clamp(0.0,scroll.position.maxScrollExtent).toDouble();
    if(MediaQuery.disableAnimationsOf(context))scroll.jumpTo(next);
    else scroll.animateTo(next,duration:DesktopStyle.motion(context,220),curve:Curves.easeOutCubic);
  }
  @override void dispose(){scroll.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsets.fromLTRB(28,4,0,28),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Padding(padding:const EdgeInsets.only(right:28),child:Row(children:[
        const Expanded(child:Text('Explore platforms',style:TextStyle(fontSize:22,fontWeight:FontWeight.w700))),
        if(widget.selected.key!='all')TextButton(onPressed:()=>widget.onSelected(PlatformBrand.all),child:const Text('All')),
        Text(widget.region,style:const TextStyle(color:DesktopStyle.muted,fontSize:12)),
        IconButton(tooltip:'Previous platforms',onPressed:()=>move(-480),icon:const Icon(Icons.chevron_left)),
        IconButton(tooltip:'More platforms',onPressed:()=>move(480),icon:const Icon(Icons.chevron_right)),
      ])),
      const SizedBox(height:12),
      Listener(onPointerSignal:(event){
        if(event is PointerScrollEvent&&scroll.hasClients&&event.scrollDelta.dy.abs()>event.scrollDelta.dx.abs()){
          final delta=event.scrollDelta.dy;
          final target=(scroll.offset+delta).clamp(0.0,scroll.position.maxScrollExtent).toDouble();
          if(target!=scroll.offset)GestureBinding.instance.pointerSignalResolver.register(event,(_)=>scroll.jumpTo(target));
        }
      },child:SizedBox(height:100,child:ListView.separated(
        controller:scroll,scrollDirection:Axis.horizontal,padding:const EdgeInsets.only(right:28),
        itemCount:PlatformBrand.brands.length,separatorBuilder:(_,__)=>const SizedBox(width:14),
        itemBuilder:(context,index){
          final brand=PlatformBrand.brands[index];
          final selected=brand.key==widget.selected.key;
          final enabled=index==0||widget.configured;
          final bytes=bundledPlatformLogo(brand.key);
          final url=brand.logo(widget.providers);
          return SizedBox(width:154,child:Tooltip(message:enabled?brand.name:'Regional availability temporarily unavailable',
            child:Semantics(button:true,selected:selected,label:brand.name,child:Material(
              color:brand.color,borderRadius:BorderRadius.circular(12),clipBehavior:Clip.antiAlias,
              child:InkWell(onTap:enabled?()=>widget.onSelected(brand):null,
                child:AnimatedContainer(duration:DesktopStyle.motion(context,180),
                  decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),border:Border.all(
                    color:selected?DesktopStyle.accent:DesktopStyle.line,width:selected?3:1)),
                  padding:const EdgeInsets.symmetric(horizontal:16,vertical:14),
                  child:Opacity(opacity:enabled?1:.45,child:Center(child:brand.key=='all'?
                    const Row(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.apps_rounded,color:Colors.white),SizedBox(width:8),Text('All',style:TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.w700))]):
                    bytes!=null?Image.memory(bytes,fit:BoxFit.contain,semanticLabel:brand.name):
                    url.isNotEmpty?Image.network(url,fit:BoxFit.contain,errorBuilder:(_,__,___)=>Text(brand.name,style:const TextStyle(color:Colors.white))):
                    Text(brand.name,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700)),
                  ))))))));
        },
      ))),
      if(widget.loading)const Padding(padding:EdgeInsets.only(top:10,right:28),child:LinearProgressIndicator(minHeight:2)),
      if(!widget.configured)const Padding(padding:EdgeInsets.only(top:10,right:28),child:Text(
        'Regional subscription catalogs are currently unavailable. You can still browse movies and series.',
        style:TextStyle(color:DesktopStyle.muted,fontSize:12))),
    ]),
  );
}

class DesktopProviderBadges extends StatefulWidget{
  final DesktopMetadata metadata;
  final Movie movie;
  final String region;
  const DesktopProviderBadges({super.key,required this.metadata,required this.movie,required this.region});
  @override State<DesktopProviderBadges> createState()=>_DesktopProviderBadgesState();
}
class _DesktopProviderBadgesState extends State<DesktopProviderBadges>{
  late Future<List<PlatformBrand>> brands=widget.metadata.brandsFor(widget.movie,widget.region);
  @override void didUpdateWidget(covariant DesktopProviderBadges oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.movie.id!=widget.movie.id||oldWidget.region!=widget.region||oldWidget.metadata!=widget.metadata){
      brands=widget.metadata.brandsFor(widget.movie,widget.region);
    }
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<PlatformBrand>>(
    future:brands,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return const SizedBox.shrink();
      final matches=snapshot.data??[];
      if(matches.isEmpty)return const SizedBox.shrink();
      return Tooltip(message:'Subscription availability in ${widget.region}: ${matches.map((b)=>b.name).join(', ')} (JustWatch via TMDB)',
        child:Container(padding:const EdgeInsets.all(4),
          decoration:BoxDecoration(color:DesktopStyle.scrim,borderRadius:BorderRadius.circular(6)),
          child:Row(mainAxisSize:MainAxisSize.min,children:[
            for(final b in matches.take(2))Padding(padding:const EdgeInsets.symmetric(horizontal:2),
              child:SizedBox(width:23,height:23,child:bundledPlatformBadgeIcon(b.key)!=null?
                Image.memory(bundledPlatformBadgeIcon(b.key)!,fit:BoxFit.contain,semanticLabel:b.name):
                FittedBox(child:Text(b.name,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700))))),
            if(matches.length>2)Text('+${matches.length-2}',style:const TextStyle(fontSize:10,color:Colors.white)),
          ])));
    });
}

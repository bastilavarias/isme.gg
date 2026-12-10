import 'package:flutter/material.dart';
import 'design.dart';

/// Static, non-focusable placeholders. No animations, image fetches or fake titles.
class CatalogSkeleton extends StatelessWidget{
  final double height;
  final double? width;
  const CatalogSkeleton({super.key,required this.height,this.width});
  @override Widget build(BuildContext context)=>ExcludeSemantics(child:Container(width:width,height:height,
    decoration:BoxDecoration(color:CinemaColors.ink.withValues(alpha:.075),borderRadius:BorderRadius.circular(8))));
}
class CatalogHeroSkeleton extends StatelessWidget{
  final double height,gutter;
  const CatalogHeroSkeleton({super.key,required this.height,this.gutter=16});
  @override Widget build(BuildContext context)=>Padding(padding:EdgeInsets.symmetric(horizontal:gutter,vertical:12),
    child:Stack(alignment:Alignment.bottomLeft,children:[
      CatalogSkeleton(height:height,width:double.infinity),
      const Padding(padding:EdgeInsets.all(16),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        CatalogSkeleton(height:22,width:180),SizedBox(height:10),CatalogSkeleton(height:10,width:230),
        SizedBox(height:16),CatalogSkeleton(height:38,width:100),
      ])),
    ]));
}
class CatalogShelfSkeleton extends StatelessWidget{
  final String title;
  final bool ranked,tv;
  final double? posterWidth,posterHeight;
  const CatalogShelfSkeleton({super.key,required this.title,this.ranked=false,this.tv=false,this.posterWidth,this.posterHeight});
  @override Widget build(BuildContext context)=>LayoutBuilder(builder:(context,box){
    final width=posterWidth??(tv?132.0:(box.maxWidth/3.35).clamp(92.0,142.0).toDouble());
    final height=posterHeight??(tv?204.0:width*1.5+23);
    final gutter=tv?40.0:16.0;
    return Padding(padding:const EdgeInsets.only(bottom:18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Padding(padding:EdgeInsets.symmetric(horizontal:gutter,vertical:8),child:Text(title,style:TextStyle(fontSize:tv?22:19,fontWeight:FontWeight.w700))),
      SizedBox(height:height,child:ListView.separated(physics:const NeverScrollableScrollPhysics(),
        padding:EdgeInsets.symmetric(horizontal:gutter),scrollDirection:Axis.horizontal,itemCount:6,
        separatorBuilder:(_,__)=>const SizedBox(width:10),
        itemBuilder:(_,__)=>SizedBox(width:ranked?width*(tv?190/132:1.52):width,
          child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
            if(ranked)Padding(padding:const EdgeInsets.only(right:3),child:CatalogSkeleton(height:height*.55,width:width*.40)),
            Expanded(child:CatalogSkeleton(height:height)),
          ])))),
    ]));
  });
}
String loadingShelfTitle(String key,String fallback)=>switch(key){
  'weekly_movies'=>'Top 10 Movies This Week',
  'weekly_tv'||'weekly_series'=>'Top 10 TV Shows This Week',
  'weekly_anime'=>'Top 10 Anime This Week',
  _=>fallback,
};

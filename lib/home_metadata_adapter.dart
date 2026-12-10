import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog_region.dart';
import 'engine.dart';
import 'metadata_catalog_client.dart';
import 'metadata_home.dart';
import 'media_identity.dart';

/// Data only: Home continues to render its established Movie shelves,
/// ranked posters, hero and original title routes.
class HomeMetadataAdapter {
  final MetadataCatalogClient client;
  HomeMetadataAdapter(SharedPreferences prefs,{MetadataCatalogClient? client}):client=client??MetadataCatalogClient(prefs);
  bool get configured=>client.configured;
  MetadataHome? cached(String region)=>client.cached(region);
  Future<MetadataHome?> refresh(String region)async{
    if(!client.configured)return null;
    try{return await client.refresh(region);}catch(_){return null;}
  }
  Future<Movie> resolveTitle(Movie movie)async{
    final id=MediaIdentity.tmdb(movie.id);
    if(id==null||movie.isEpisode)return movie;
    if(!MediaIdentity.valid(movie.id,episodic:movie.episodic,tmdbId:movie.tmdbId)){
      throw const FormatException('Metadata identity mismatch');
    }
    final data=await client.titleDetails(movie.episodic?'tv':'movie',id);
    final imdb=data['imdb_id'];
    final date=data[movie.episodic?'first_air_date':'release_date'];
    if(imdb is! String||!RegExp(r'^tt[0-9]{7,10}$').hasMatch(imdb)||
        !MediaIdentity.compatibleYears(movie.year,date is String?date:'')){
      throw const FormatException('Metadata identity unavailable or conflicting');
    }
    return Movie.fromJson({...movie.toJson(),'id':'imdb:$imdb',
      if(date is String&&date.isNotEmpty)'releaseDate':date,
      if(data['runtime'] is int&&(data['runtime'] as int)>0)'runtime':'${data['runtime']} min',
    });
  }
  void close()=>client.close();
  static Map<String,CatalogSnapshot> snapshots(MetadataHome home){
    final out=<String,CatalogSnapshot>{};
    for(final row in home.shelves){
      final key=switch(row.key){
        'weekly_movies'=>'weekly_movies','weekly_tv'=>'weekly_tv',
        'new_releases'=>'recent_home',
        'regional_movies'=>'region_movies','regional_tv'=>'region_tv',
        _=>null,
      };
      if(key==null||row.items.isEmpty)continue;
      final movies=row.items.where((t)=>t.id<=999999999).map((t)=>Movie(
        id:'tmdb:${t.kind}:${t.id}',tmdbId:t.id,title:t.title,
        type:t.kind=='tv'?'Series':'Movie',poster:t.poster,backdrop:t.backdrop,
        description:t.overview,releaseDate:t.date,year:t.date.length>=4?t.date.substring(0,4):'',
      )).toList();
      if(movies.isEmpty)continue;
      final weekly=key.startsWith('weekly_')&&movies.length==10;
      out[key]=CatalogSnapshot(movies,cacheHit:true,stale:false,source:weekly?'tmdb_weekly':'metadata');
    }
    return out;
  }
}

/// Only the requested dropdown is new UI; never render duplicate posters.
class HomeRegionSelector extends StatelessWidget{
  final SharedPreferences prefs;
  final VoidCallback onChanged;
  final FocusNode? focusNode;
  final bool loading;
  const HomeRegionSelector({super.key,required this.prefs,required this.onChanged,this.focusNode,this.loading=false});
  @override Widget build(BuildContext context)=>Align(alignment:Alignment.centerRight,
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:360),child:Row(children:[
      const Expanded(flex:2,child:Text('Content region')),
      const SizedBox(width:8),
      if(loading)Padding(padding:const EdgeInsets.only(right:8),child:SizedBox.square(dimension:14,child:CircularProgressIndicator(strokeWidth:2,color:Theme.of(context).colorScheme.primary))),
      Expanded(flex:3,child:DropdownButton<String>(
        isExpanded:true,focusNode:focusNode,value:CatalogRegion.current(prefs),
        items:[for(final e in CatalogRegion.labels.entries)DropdownMenuItem(
          value:e.key,child:Text(e.value,maxLines:1,overflow:TextOverflow.ellipsis))],
        onChanged:(value)async{
          if(value==null||value==CatalogRegion.current(prefs))return;
          try{await CatalogRegion.choose(prefs,value);if(context.mounted)onChanged();}catch(_){}
        },
      )),
    ])));
}

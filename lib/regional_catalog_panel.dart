import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog_region.dart';
import 'design.dart';
import 'metadata_catalog_client.dart';
import 'metadata_home.dart';

/// Shared Home metadata shelves. A catalog title is not verified playback
/// availability; these cards expose metadata details only. The existing
/// library/search/title routes are not modified by the regional adapter.
class RegionalCatalogPanel extends StatefulWidget{
  final SharedPreferences prefs;
  final bool tv;
  final FocusNode? selectorFocus;
  final MetadataCatalogClient? client;
  const RegionalCatalogPanel({super.key,required this.prefs,this.tv=false,this.selectorFocus,this.client});
  @override State<RegionalCatalogPanel> createState()=>_RegionalCatalogPanelState();
}
class _RegionalCatalogPanelState extends State<RegionalCatalogPanel>{
  late final service=widget.client??MetadataCatalogClient(widget.prefs);
  late String region=CatalogRegion.current(widget.prefs);
  MetadataHome? home;
  int revision=0;
  bool busy=false,failed=false,saving=false;
  @override void initState(){super.initState();load();}
  @override void didUpdateWidget(covariant RegionalCatalogPanel old){
    super.didUpdateWidget(old);
    final saved=CatalogRegion.current(widget.prefs);
    if(saved!=region&&!saving){
      revision++;
      region=saved;
      home=null;
      busy=false;
      failed=false;
      // Build already scheduled by parent; avoid setState during its build.
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)load();});
    }
  }
  Future<void> load()async{
    final run=++revision,requested=region;
    if(!service.configured)return;
    setState((){home=service.cached(requested);busy=true;failed=false;});
    try{
      final data=await service.refresh(requested);
      if(mounted&&run==revision&&requested==region)setState(()=>home=data);
    }catch(_){
      if(mounted&&run==revision)setState(()=>failed=true);
    }finally{
      if(mounted&&run==revision)setState(()=>busy=false);
    }
  }
  Future<void> choose(String? value)async{
    if(value==null||value==region||saving)return;
    setState(()=>saving=true);
    try{
      await CatalogRegion.choose(widget.prefs,value);
      if(!mounted)return;
      revision++;
      setState((){region=value;home=null;busy=false;failed=false;});
      unawaited(load());
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save catalog region.')));
    }finally{if(mounted)setState(()=>saving=false);}
  }
  @override void dispose(){revision++;if(widget.client==null)service.close();super.dispose();}
  Future<void> details(MetadataTitle title)=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
    title:Text(title.title),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(title.poster.isNotEmpty)Center(child:SizedBox(width:120,height:180,child:CinemaArt(title.poster,cacheWidth:342))),
      const SizedBox(height:12),
      Text([title.kind=='movie'?'Movie':'TV series',if(title.date.isNotEmpty)title.date].join(' · ')),
      const SizedBox(height:10),Text(title.overview.isEmpty?'No description available.':title.overview),
      const SizedBox(height:10),const Text('Metadata from TMDB. Availability is not verified.',style:TextStyle(color:CinemaColors.muted,fontSize:12)),
    ])),
    actions:[TextButton(autofocus:widget.tv,onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))]));
  Widget shelf(MetadataShelf shelf)=>Padding(padding:const EdgeInsets.only(top:12),child:Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(shelf.label,style:TextStyle(fontSize:widget.tv?21:18,fontWeight:FontWeight.w700)),
      const SizedBox(height:8),
      SizedBox(height:widget.tv?210:180,child:ListView.separated(
        key:PageStorageKey('regional:$region:${shelf.key}'),scrollDirection:Axis.horizontal,
        itemCount:shelf.items.length,separatorBuilder:(_,__)=>const SizedBox(width:10),
        itemBuilder:(_,index){
          final title=shelf.items[index];
          return SizedBox(width:widget.tv?130:112,child:RemoteTile(
            label:title.title,onPressed:()=>details(title),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(7),child:CinemaArt(title.poster,cacheWidth:342))),
              Padding(padding:const EdgeInsets.all(4),child:Text(title.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12))),
            ])));
        })),
    ]));
  @override Widget build(BuildContext context)=>Padding(
    padding:EdgeInsets.symmetric(horizontal:widget.tv?40:16,vertical:8),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        const Expanded(child:Text('Content region',style:TextStyle(fontWeight:FontWeight.w600))),
        DropdownButton<String>(focusNode:widget.selectorFocus,value:region,
          items:[for(final entry in CatalogRegion.labels.entries)DropdownMenuItem(value:entry.key,child:Text(entry.value))],
          onChanged:saving?null:choose),
      ]),
      if(!service.configured)const Text('Regional catalog is not connected yet. Existing catalog remains available.',style:TextStyle(fontSize:12,color:CinemaColors.muted))
      else ...[
        if(busy)const LinearProgressIndicator(minHeight:2),
        if(failed)Row(children:[
          Expanded(child:Text(home==null?'Regional catalog unavailable. Existing catalog remains available.':'Showing saved catalog; refresh unavailable.',style:const TextStyle(fontSize:12,color:CinemaColors.muted))),
          TextButton(onPressed:busy?null:load,child:const Text('Retry')),
        ]),
        for(final row in home?.shelves??const <MetadataShelf>[])if(row.items.isNotEmpty)shelf(row),
        if(home!=null)const Padding(padding:EdgeInsets.only(top:8),child:Text('Metadata from TMDB · not a viewing-availability ranking',style:TextStyle(fontSize:12,color:CinemaColors.muted))),
      ],
    ]));
}

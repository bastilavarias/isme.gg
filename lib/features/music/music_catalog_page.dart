import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'music_catalog_repository.dart';
import 'music_queue.dart';
import 'now_playing_page.dart';

Future<MusicCatalogCredentials> musicCatalogCredentials()async{
  const channel=MethodChannel('gg.isme/music_addon');
  try{
    final data=await channel.invokeMapMethod<String,String>('catalogCredentials');
    return MusicCatalogCredentials(data?['key']??'',data?['packageName']??'',data?['certificate']??'');
  }catch(_){return const MusicCatalogCredentials('','','');}
}

typedef CatalogTrackAction=Future<bool> Function(MusicCatalogTrack track);

class MusicCatalogPage extends StatefulWidget {
  final String query,origin;
  final MusicCatalogRepository repository;
  final CatalogTrackAction onSave,onOpened;
  const MusicCatalogPage({super.key,required this.query,required this.origin,required this.repository,
    required this.onSave,required this.onOpened});
  @override State<MusicCatalogPage> createState()=>_MusicCatalogPageState();
}
class _MusicCatalogPageState extends State<MusicCatalogPage>{
  late final TextEditingController _query=TextEditingController(text:widget.query);
  MusicCatalogResult? _result;
  String? _error;
  bool _loading=true,_opening=false;
  int _generation=0;
  final _saved=<String>{};
  @override void initState(){super.initState();unawaited(_search(widget.query));}
  Future<void> _search(String query)async{
    final token=++_generation;
    setState((){_loading=true;_result=null;_error=null;});
    try{
      final result=await widget.repository.discover(query);
      if(mounted&&token==_generation)setState(()=>_result=result);
    }catch(_){
      if(mounted&&token==_generation)setState(()=>_error='Music catalog unavailable. Check your connection and retry.');
    }finally{
      if(mounted&&token==_generation)setState(()=>_loading=false);
    }
  }
  Future<void> _open(List<MusicCatalogTrack> items,int selected)async{
    if(_opening)return;
    _opening=true;
    try{
      // Keep the selected item visible in a bounded queue.
      final start=selected>=50?selected-25:0;
      final queue=MusicQueue(items.skip(start).take(50).map((t)=>t.track).toList(),selected-start);
      unawaited(widget.onOpened(items[selected]).catchError((Object _)=>false));
      await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>MusicNowPlayingPage(queue:queue,origin:widget.origin)));
    }finally{_opening=false;}
  }
  Future<void> _save(MusicCatalogTrack track)async{
    try{
      final ok=await widget.onSave(track);
      if(!mounted)return;
      if(ok)setState(()=>_saved.add(track.id));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(ok?'Saved to Music library':'Could not save this track.')));
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not save this track.')));
    }
  }
  void _submit(String value){
    final id=musicVideoId(value);
    if(id!=null){
      unawaited(_open([MusicCatalogTrack(id,'YouTube track · $id','YouTube')],0));return;
    }
    unawaited(_search(value));
  }
  @override void dispose(){_generation++;_query.dispose();widget.repository.close();super.dispose();}
  @override Widget build(BuildContext context){
    final tracks=_result?.tracks??const <MusicCatalogTrack>[];
    return Scaffold(
      appBar:AppBar(title:const Text('Music')),
      body:SafeArea(child:Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(16,8,16,8),child:TextField(
          controller:_query,textInputAction:TextInputAction.search,maxLength:160,
          onSubmitted:_submit,decoration:InputDecoration(
            hintText:'Search songs, artists or paste a link',counterText:'',
            prefixIcon:const Icon(Icons.search),suffixIcon:IconButton(
              tooltip:'Search music',icon:const Icon(Icons.arrow_forward),
              onPressed:()=>_submit(_query.text)),
            border:const OutlineInputBorder(),
          ),
        )),
        SizedBox(height:44,child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),children:[
          for(final category in ['All','OPM','Electronic','Pop'])
            Padding(padding:const EdgeInsets.only(right:8),child:ActionChip(label:Text(category),onPressed:(){
              final value=category=='All'?'':category;_query.text=value;unawaited(_search(value));
            })),
        ])),
        if(_loading)const LinearProgressIndicator(),
        if(_result!=null)Padding(padding:const EdgeInsets.fromLTRB(16,12,16,4),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[Expanded(child:Text(_result!.source,style:Theme.of(context).textTheme.titleMedium)),
            Text('${tracks.length} results')]),
          if(_result!.notice!=null)Text(_result!.notice!,style:Theme.of(context).textTheme.bodySmall),
        ])),
        Expanded(child:_loading?const Center(child:CircularProgressIndicator()):
          _error!=null?Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
            Text(_error!,textAlign:TextAlign.center),OutlinedButton(onPressed:()=>_search(_query.text),child:const Text('Retry')),
          ]))):tracks.isEmpty?const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('No matching tracks. Try a different search or paste a YouTube watch link.',textAlign:TextAlign.center))):
          ListView.builder(itemCount:tracks.length,itemBuilder:(context,index){
            final track=tracks[index];
            return ListTile(
              contentPadding:const EdgeInsets.symmetric(horizontal:16,vertical:4),
              leading:ClipRRect(borderRadius:BorderRadius.circular(8),child:Image.network(track.thumbnail,width:76,height:52,fit:BoxFit.cover,
                errorBuilder:(_,_,_)=>const SizedBox(width:76,height:52,child:Icon(Icons.music_note)))),
              title:Text(track.title,maxLines:2,overflow:TextOverflow.ellipsis),
              subtitle:Text(track.channel,maxLines:1,overflow:TextOverflow.ellipsis),
              onTap:()=>unawaited(_open(tracks,index)),
              trailing:IconButton(tooltip:_saved.contains(track.id)?'Saved':'Save to library',
                icon:Icon(_saved.contains(track.id)?Icons.bookmark:Icons.bookmark_border),
                onPressed:_saved.contains(track.id)?null:()=>unawaited(_save(track))),
            );
          })),
      ])),
    );
  }
}

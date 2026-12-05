import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_preferences.dart';
import 'player_preferences.dart';
import 'package:video_player/video_player.dart';
import 'design.dart';
import 'engine.dart';
import 'offline_downloads.dart';

typedef OfflinePlayback = Future<void> Function(BuildContext context,String path);
const _offlineShortcuts=<ShortcutActivator,Intent>{
  SingleActivator(LogicalKeyboardKey.select,includeRepeats:false):ActivateIntent(),
};
String offlineBytes(int bytes){
  if(bytes>=1024*1024*1024)return (bytes/(1024*1024*1024)).toStringAsFixed(2)+' GiB';
  return (bytes/(1024*1024)).toStringAsFixed(1)+' MiB';
}
String offlineTitle(OfflineJob job){
  final parts=job.episode.split(':');
  return parts.length==3?job.movie.title+' · S'+parts[1]+' E'+parts[2]:job.movie.title;
}
bool _showProgress(OfflineJob job) => job.status != OfflineStatus.complete &&
    (job.progress != null || job.status == OfflineStatus.resolving ||
      job.status == OfflineStatus.downloading);

Widget _offlineProgress(OfflineJob job,{double minHeight=4})=>LinearProgressIndicator(
    value:job.progress,minHeight:minHeight,color:CinemaColors.accent,backgroundColor:const Color(0xFF403A34));

Future<void> _saveOfflineAction(BuildContext context,FutureOr<void> Function() action)async{
  try{await action();}catch(error){
    if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
      error is OfflineException?error.message:'Could not save download settings or state. Check storage.')));
  }
}

String offlineState(OfflineJob job){
  switch(job.status){
    case OfflineStatus.queued:return 'Queued';
    case OfflineStatus.resolving:return 'Preparing media…';
    case OfflineStatus.paused:return job.error.isEmpty?'Paused':'Paused · '+job.error;
    case OfflineStatus.failed:return job.error.isEmpty?'Transfer interrupted':job.error;
    case OfflineStatus.complete:return 'Available offline';
    case OfflineStatus.downloading:
      final base=offlineBytes(job.received)+' / '+offlineBytes(job.total);
      if(job.speed<=0)return base;
      final seconds=((job.total-job.received)/job.speed).ceil();
      final eta=seconds<60?'$seconds s':(seconds/60).ceil().toString()+' min';
      return base+' · '+(job.speed/(1024*1024)).toStringAsFixed(1)+' MiB/s · '+eta;
  }
}
/// A returned record with a null source means Automatic; a null record
/// means the user cancelled. Source discovery is read-only and on demand.
Future<({OfflineSource? source})?> chooseOfflineSource(BuildContext context,OfflineLibrary manager,
    Movie movie,String episode,{OfflineSource? selected}) async{
  Future<List<OfflineSource>> lookup()=>manager.sources(movie,episode);
  var pending=lookup();
  return showDialog<({OfflineSource? source})>(context:context,builder:(ctx)=>StatefulBuilder(
    builder:(ctx,update)=>Shortcuts(shortcuts:_offlineShortcuts,child:AlertDialog(
      title:const Text('Download source'),
      content:SizedBox(width:520,height:360,child:Column(children:[
        ListTile(
          leading:Icon(selected==null?Icons.radio_button_checked:Icons.radio_button_off),
          title:const Text('Automatic'),subtitle:const Text('Let isme.gg select the source'),
          onTap:()=>Navigator.pop(ctx,(source:null as OfflineSource?))),
        const Divider(),
        Expanded(child:FutureBuilder<List<OfflineSource>>(future:pending,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done){
            return const Center(child:CircularProgressIndicator());
          }
          if(snapshot.hasError){
            return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
              const Text('Could not load sources. You can retry or use Automatic.'),
              TextButton(onPressed:()=>update(()=>pending=lookup()),child:const Text('Retry'))
            ]));
          }
          final sources=snapshot.data??[];
          if(sources.isEmpty)return const Center(child:Text('No sources available.'));
          return ListView.builder(itemCount:sources.length,itemBuilder:(_,i){
            final source=sources[i];
            return ListTile(
              leading:Icon(source.key==selected?.key?Icons.radio_button_checked:Icons.radio_button_off),
              title:Text(source.name.isEmpty?'Unnamed source':source.name,softWrap:true),
              onTap:()=>Navigator.pop(ctx,(source:source)));
          });
        }))
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel'))]))));
}

Future<void> confirmOfflineDownload(BuildContext context,OfflineLibrary manager,Movie movie,{String episode=''})async{
  if(manager.contains(movie,episode)){
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Already in Downloads.')));
    return;
  }
  OfflineSource? selected;
  final accepted=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>
    Shortcuts(shortcuts:_offlineShortcuts,child:AlertDialog(
    title:const Text('Download for offline viewing?'),
    content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(movie.title+'\n\nOnly download media you have permission to save. The transfer uses device storage and your network connection. ${manager.mobile?'Downloads can continue when you leave the app. Force-stopping or system restrictions may interrupt them.':'Downloads can continue while minimized. Exiting isme.gg may interrupt them.'}'),
      if(manager.supportsSources)...[
        const SizedBox(height:12),
        ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.tune),title:const Text('Download source'),
          subtitle:Text(selected?.name??'Automatic',maxLines:3,overflow:TextOverflow.ellipsis),
          trailing:const Icon(Icons.chevron_right),
          onTap:()async{
            final choice=await chooseOfflineSource(ctx,manager,movie,episode,selected:selected);
            if(choice!=null&&ctx.mounted)update(()=>selected=choice.source);
          }),
      ]
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Download'))]))));
  if(accepted!=true||!context.mounted)return;
  try{
    await manager.enqueue(movie,episode:episode,source:selected);
    if(!context.mounted)return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Added to Downloads.')));
  }catch(error){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error is OfflineException?error.message:'Could not add download. Check storage.')));}
}

/// Select a batch of already-aired episodes; platform adapters retain their own identity format.
Future<void> confirmOfflineBatch(BuildContext context,OfflineLibrary manager,
    List<(Movie,String,String)> episodes)async{
  final available=episodes.where((e)=>!manager.contains(e.$1,e.$2)).toList();
  if(available.isEmpty){
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('All available episodes are already in Downloads.')));
    return;
  }
  final selected=<int>{for(var i=0;i<available.length;i++)i};
  final selections=< (String,String),OfflineSource>{};
  final accepted=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(
    builder:(ctx,update)=>Shortcuts(shortcuts:_offlineShortcuts,child:AlertDialog(
      title:const Text('Download episodes'),
      content:SizedBox(width:420,height:320,child:Column(children:[
        const Text('Only save media you have permission to download. Episodes transfer one at a time.'),
        CheckboxListTile(title:const Text('Select all'),value:selected.length==available.length,
          onChanged:(v)=>update((){selected.clear();if(v==true)selected.addAll(List.generate(available.length,(i)=>i));})),
        Expanded(child:ListView.builder(itemCount:available.length,itemBuilder:(_,i){
          final item=available[i],key=(available[i].$1.id,available[i].$2);
          return Row(children:[
            Expanded(child:CheckboxListTile(
              title:Text(item.$3),value:selected.contains(i),
              subtitle:manager.supportsSources?Text(selections[key]?.name??'Automatic',maxLines:2,overflow:TextOverflow.ellipsis):null,
              onChanged:(v)=>update((){if(v==true)selected.add(i);else selected.remove(i);}))),
            if(manager.supportsSources)IconButton(tooltip:'Choose episode source',icon:const Icon(Icons.tune),
              onPressed:!selected.contains(i)?null:()async{
                final choice=await chooseOfflineSource(ctx,manager,item.$1,item.$2,selected:selections[key]);
                if(choice!=null&&ctx.mounted)update((){
                  final source=choice.source;
                  if(source==null)selections.remove(key);else selections[key]=source;
                });
              }),
          ]);
        }))
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:selected.isEmpty?null:()=>Navigator.pop(ctx,true),child:Text('Download ${selected.length} episodes'))]))));
  if(accepted!=true||!context.mounted)return;
  try{
    final count=await manager.enqueueBatch([for(var i=0;i<available.length;i++)if(selected.contains(i))(available[i].$1,available[i].$2)],selections:selections);
    if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$count episodes added to Downloads.')));
  }catch(error){
    if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error is OfflineException?error.message:'Could not add downloads. Check storage.')));
  }
}

class OfflineTray extends StatelessWidget{
  final OfflineLibrary manager;
  final VoidCallback onOpen;
  const OfflineTray({super.key,required this.manager,required this.onOpen});
  @override Widget build(BuildContext context)=>ListenableBuilder(listenable:manager,builder:(context,_){
    final active=manager.active;
    final queued=manager.jobs.where((j)=>j.status==OfflineStatus.queued).length;
    if(active==null&&queued==0)return const SizedBox.shrink();
    return Material(color:Theme.of(context).colorScheme.surface,child:InkWell(onTap:onOpen,
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Row(children:[const Icon(Icons.downloading,color:CinemaColors.accent),const SizedBox(width:10),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            Text(active==null?'Downloads':offlineTitle(active),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600)),
            Text(active==null?'$queued queued':offlineState(active),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11)),
          ])),
          if(active!=null&&active.status!=OfflineStatus.paused)IconButton(tooltip:'Pause download',onPressed:()=>_saveOfflineAction(context,()=>manager.pause(active)),icon:const Icon(Icons.pause)),
          IconButton(tooltip:'Open Downloads',onPressed:onOpen,icon:const Icon(Icons.expand_less)),
        ]),
        if(active!=null&&_showProgress(active))_offlineProgress(active,minHeight:3),
      ]))));
  });
}

class OfflinePage extends StatelessWidget{
  final OfflineLibrary manager;
  final OfflinePlayback play;
  final bool standalone;
  const OfflinePage({super.key,required this.manager,required this.play,this.standalone=true});
  Future<void> saveAction(BuildContext context, FutureOr<void> Function() action) => _saveOfflineAction(context,action);
  Future<void> remove(BuildContext context,OfflineJob job)async{
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>Shortcuts(shortcuts:_offlineShortcuts,child:AlertDialog(
      title:const Text('Remove download?'),content:Text(offlineTitle(job)+' will be removed from local storage.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Remove'))])));
    if(confirm!=true||!context.mounted)return;
    await saveAction(context,()=>manager.remove(job));
  }
  @override Widget build(BuildContext context){
    final body=ListenableBuilder(listenable:manager,builder:(context,_){
      final jobs=manager.jobs;
      return ListView(padding:const EdgeInsets.all(16),children:[
        if(!standalone)const Text('Downloads',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
        Text('Saved on this device · '+offlineBytes(manager.usedBytes)+' used'),
        Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(manager.mobile?'Downloads can continue when you leave the app. If interrupted, resume them here.':'Downloads can continue while minimized. If interrupted, resume them here.')),
        if(manager.mobile)SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Wi-Fi or Ethernet only'),value:manager.wifiOnly,
          onChanged:(value)=>saveAction(context,()=>manager.setWifiOnly(value))),
        if(jobs.isNotEmpty)Wrap(spacing:8,children:[
          TextButton.icon(onPressed:jobs.any((j)=>j.status==OfflineStatus.queued||j.status==OfflineStatus.resolving||j.status==OfflineStatus.downloading)?()=>saveAction(context,manager.pauseAll):null,
            icon:const Icon(Icons.pause),label:const Text('Pause all')),
          TextButton.icon(onPressed:jobs.any((j)=>!manager.busy(j)&&(j.status==OfflineStatus.paused||j.status==OfflineStatus.failed))?()=>saveAction(context,manager.resumeAll):null,
            icon:const Icon(Icons.play_arrow),label:const Text('Resume all')),
        ]),
        if(jobs.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:40),child:Center(child:Text('No downloads yet. Open a title to download authorized media.'))),
        for(final job in jobs)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(offlineTitle(job),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600)),
          const SizedBox(height:4),Text(offlineState(job)),
          const SizedBox(height:4),
          Text(job.source?.name??'Automatic',maxLines:4,overflow:TextOverflow.ellipsis,
            style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:12)),
          if(_showProgress(job))...[const SizedBox(height:8),_offlineProgress(job)],
          Wrap(spacing:8,children:[
            if(job.status==OfflineStatus.complete)TextButton.icon(icon:const Icon(Icons.play_arrow),label:const Text('Play offline'),onPressed:()async{
              String? path;
              try{path=await manager.playablePath(job);}catch(_){/* Show the same safe local-file error below. */}
              if(!context.mounted)return;
              if(path!=null){await play(context,path);}
              else if(context.mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Local file is missing, incomplete or failed integrity verification.')));}
            }),
            if(job.status==OfflineStatus.queued||job.status==OfflineStatus.resolving||job.status==OfflineStatus.downloading)
              TextButton.icon(onPressed:()=>saveAction(context,()=>manager.pause(job)),icon:const Icon(Icons.pause),label:const Text('Pause')),
            if(job.status==OfflineStatus.failed||job.status==OfflineStatus.paused)
              TextButton.icon(onPressed:manager.busy(job)?null:()=>saveAction(context,()=>manager.resume(job)),icon:const Icon(Icons.play_arrow),label:const Text('Resume')),
            TextButton.icon(onPressed:()=>remove(context,job),icon:const Icon(Icons.delete_outline),
              label:Text(job.status==OfflineStatus.complete?'Delete':'Cancel')),
          ])
        ]))),
      ]);
    });
    return Shortcuts(shortcuts:_offlineShortcuts,child:standalone?Scaffold(appBar:AppBar(title:const Text('Downloads')),body:body):body);
  }
}

Future<void> playAndroidOffline(BuildContext context,String path) async{
  await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>_OfflineVideo(path)));
}
class _OfflineVideo extends StatefulWidget{
  final String path;
  const _OfflineVideo(this.path);
  @override State<_OfflineVideo> createState()=>_OfflineVideoState();
}
class _OfflineVideoState extends State<_OfflineVideo>{
  late final VideoPlayerController controller=VideoPlayerController.file(File(widget.path));
  bool ready=false,failed=false;
  @override void initState(){super.initState();unawaited(open());}
  Future<void> open()async{
    try{
      await controller.initialize();if(!mounted)return;
      try{
        final prefs=await SharedPreferences.getInstance();
        if(!mounted)return;
        if(controller.isAudioTrackSupportAvailable()){
          final tracks=await controller.getAudioTracks();
          final preferred=preferredAudioTrack(tracks,AppPreferences.audio(prefs));
          if(mounted&&preferred!=null&&!preferred.isSelected)await controller.selectAudioTrack(preferred.id);
        }
      }catch(_){/* Keep the decoder's default audio. */}
      if(!mounted)return;
      setState(()=>ready=true);await controller.play();
    }catch(_){if(mounted)setState(()=>failed=true);}
  }
  Future<void> chooseAudio()async{
    try{
      final tracks=await controller.getAudioTracks();
      if(!mounted)return;
      final id=await showDialog<String>(context:context,builder:(ctx)=>Shortcuts(shortcuts:_offlineShortcuts,child:SimpleDialog(
        title:const Text('Audio tracks'),children:[
          for(final t in tracks)TextButton(autofocus:t.isSelected,onPressed:()=>Navigator.pop(ctx,t.id),
            child:Text('${audioTrackLabel(t).isEmpty?t.id:audioTrackLabel(t)}${t.isSelected?' (selected)':''}')),
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close')),
        ])));
      if(mounted&&id!=null)await controller.selectAudioTrack(id);
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not switch audio track.')));}
  }
  @override void dispose(){unawaited(controller.dispose());super.dispose();}
  @override Widget build(BuildContext context)=>Shortcuts(shortcuts:_offlineShortcuts,child:Scaffold(appBar:AppBar(title:const Text('Offline playback'),actions:[
    if(ready&&controller.isAudioTrackSupportAvailable())IconButton(tooltip:'Audio tracks',onPressed:chooseAudio,icon:const Icon(Icons.audiotrack))
  ]),
    body:failed?const Center(child:Text('Unable to play this file on this device.')):!ready?const Center(child:CircularProgressIndicator()):
      ValueListenableBuilder<VideoPlayerValue>(valueListenable:controller,builder:(context,v,_)=>Column(children:[
        Expanded(child:Center(child:AspectRatio(aspectRatio:v.aspectRatio,child:VideoPlayer(controller)))),
        SafeArea(top:false,child:Column(children:[
          VideoProgressIndicator(controller,allowScrubbing:true,padding:const EdgeInsets.all(12)),
          IconButton(tooltip:v.isPlaying?'Pause':'Play',onPressed:()=>v.isPlaying?controller.pause():controller.play(),
            icon:Icon(v.isPlaying?Icons.pause:Icons.play_arrow),iconSize:40),
          if(v.hasError)const Text('Playback unavailable for this file.'),
        ]))
      ]))));
}

import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'design.dart';
import 'engine.dart';
import 'offline_downloads.dart';

typedef OfflinePlayback = Future<void> Function(BuildContext context,String path);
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

String offlineState(OfflineJob job){
  switch(job.status){
    case OfflineStatus.queued:return 'Queued';
    case OfflineStatus.resolving:return 'Preparing media…';
    case OfflineStatus.paused:return 'Paused';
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
Future<void> confirmOfflineDownload(BuildContext context,OfflineDownloads manager,Movie movie,{String episode=''})async{
  if(manager.contains(movie,episode)){
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Already in Downloads.')));
    return;
  }
  final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
    title:const Text('Download for offline viewing?'),
    content:Text(movie.title+'\n\nOnly download media you have permission to save. The transfer uses device storage and your network connection. Keep the app open; downloads pause or stop when it closes.'),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('I have permission · Download'))]));
  if(accepted!=true||!context.mounted)return;
  try{
    manager.enqueue(movie,episode:episode);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Added to Downloads.')));
  }catch(_){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not add download. Check storage.')));}
}

class OfflineTray extends StatelessWidget{
  final OfflineDownloads manager;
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
          if(active!=null&&active.status!=OfflineStatus.paused)IconButton(tooltip:'Pause download',onPressed:()=>manager.pause(active),icon:const Icon(Icons.pause)),
          IconButton(tooltip:'Open Downloads',onPressed:onOpen,icon:const Icon(Icons.expand_less)),
        ]),
        if(active!=null&&_showProgress(active))LinearProgressIndicator(value:active.progress,minHeight:3),
      ]))));
  });
}

class OfflinePage extends StatelessWidget{
  final OfflineDownloads manager;
  final OfflinePlayback play;
  final bool standalone;
  const OfflinePage({super.key,required this.manager,required this.play,this.standalone=true});
  void saveAction(BuildContext context, VoidCallback action) {
    try {
      action();
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save download settings or state. Check storage.')));
    }
  }
  Future<void> remove(BuildContext context,OfflineJob job)async{
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Remove download?'),content:Text(offlineTitle(job)+' will be removed from local storage.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Remove'))]));
    if(confirm!=true||!context.mounted)return;
    try{manager.remove(job);}catch(_){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not remove download.')));}
  }
  @override Widget build(BuildContext context){
    final body=ListenableBuilder(listenable:manager,builder:(context,_){
      final jobs=manager.jobs;
      return ListView(padding:const EdgeInsets.all(16),children:[
        if(!standalone)const Text('Downloads',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
        Text('Saved on this device · '+offlineBytes(manager.usedBytes)+' used / '+offlineBytes(OfflineDownloads.maxLibraryBytes)+' limit'),
        const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('Keep isme.gg open while downloading. Interrupted downloads can be resumed from this page.')),
        if(manager.mobile)SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Wi-Fi only'),value:manager.wifiOnly,
          onChanged:(value)=>saveAction(context,()=>manager.setWifiOnly(value))),
        if(jobs.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:40),child:Center(child:Text('No downloads yet. Open a title to download authorized media.'))),
        for(final job in jobs)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(offlineTitle(job),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600)),
          const SizedBox(height:4),Text(offlineState(job)),
          if(_showProgress(job))...[const SizedBox(height:8),LinearProgressIndicator(value:job.progress)],
          Wrap(spacing:8,children:[
            if(job.status==OfflineStatus.complete)TextButton.icon(icon:const Icon(Icons.play_arrow),label:const Text('Play offline'),onPressed:()async{
              final path=await manager.playablePath(job);
              if(!context.mounted)return;
              if(path!=null){await play(context,path);}
              else if(context.mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Local file is missing, incomplete or failed integrity verification.')));}
            }),
            if(job.status==OfflineStatus.queued||job.status==OfflineStatus.resolving||job.status==OfflineStatus.downloading)
              TextButton.icon(onPressed:()=>manager.pause(job),icon:const Icon(Icons.pause),label:const Text('Pause')),
            if(job.status==OfflineStatus.failed||job.status==OfflineStatus.paused)
              TextButton.icon(onPressed:manager.busy(job)?null:()=>saveAction(context,()=>manager.resume(job)),icon:const Icon(Icons.play_arrow),label:const Text('Resume')),
            TextButton.icon(onPressed:()=>remove(context,job),icon:const Icon(Icons.delete_outline),
              label:Text(job.status==OfflineStatus.complete?'Delete':'Cancel')),
          ])
        ]))),
      ]);
    });
    return standalone?Scaffold(appBar:AppBar(title:const Text('Downloads')),body:body):body;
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
    try{await controller.initialize();if(!mounted)return;setState(()=>ready=true);await controller.play();}
    catch(_){if(mounted)setState(()=>failed=true);}
  }
  @override void dispose(){unawaited(controller.dispose());super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Offline playback')),
    body:failed?const Center(child:Text('Unable to play this file on this device.')):!ready?const Center(child:CircularProgressIndicator()):
      ValueListenableBuilder<VideoPlayerValue>(valueListenable:controller,builder:(context,v,_)=>Column(children:[
        Expanded(child:Center(child:AspectRatio(aspectRatio:v.aspectRatio,child:VideoPlayer(controller)))),
        SafeArea(top:false,child:Column(children:[
          VideoProgressIndicator(controller,allowScrubbing:true,padding:const EdgeInsets.all(12)),
          IconButton(tooltip:v.isPlaying?'Pause':'Play',onPressed:()=>v.isPlaying?controller.pause():controller.play(),
            icon:Icon(v.isPlaying?Icons.pause:Icons.play_arrow),iconSize:40),
          if(v.hasError)const Text('Playback unavailable for this file.'),
        ]))
      ])));
}

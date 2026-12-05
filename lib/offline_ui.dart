import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'offline_player.dart';
import 'design.dart';
import 'engine.dart';
import 'offline_downloads.dart';

typedef OfflinePlayback = Future<void> Function(BuildContext context,String path,OfflineJob job);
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
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Download'))]));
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

class OfflinePage extends StatefulWidget{
  final OfflineDownloads manager;
  final OfflinePlayback play;
  final bool standalone;
  const OfflinePage({super.key,required this.manager,required this.play,this.standalone=true});
  @override State<OfflinePage> createState()=>_OfflinePageState();
}
class _OfflinePageState extends State<OfflinePage>{
  OfflineDownloads get manager=>widget.manager;
  String? openingId;
  Future<void> openDownload(OfflineJob job)async{
    if(openingId!=null)return;
    setState(()=>openingId=job.id);
    try{
      final path=await manager.playablePath(job);
      if(!mounted)return;
      if(path!=null){await widget.play(context,path,job);}
      else{ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Local file is missing, incomplete or failed integrity verification.')));}
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open the downloaded video.')));
    }finally{if(mounted)setState(()=>openingId=null);}
  }
  Future<void> verifyDownload(OfflineJob job)async{
    if(openingId!=null)return;
    setState(()=>openingId=job.id);
    try{
      final path=await manager.playablePath(job,forceVerify:true);
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(path==null?
        'Local file is missing, incomplete or failed integrity verification.':'Download integrity verified.')));
    }finally{if(mounted)setState(()=>openingId=null);}
  }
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
        if(!widget.standalone)const Text('Downloads',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
        Text('Saved on this device · '+offlineBytes(manager.usedBytes)+' used'),
        const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('Keep isme.gg open while downloading. Interrupted downloads can be resumed from this page.')),
        if(manager.mobile)SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Wi-Fi only'),value:manager.wifiOnly,
          onChanged:(value)=>saveAction(context,()=>manager.setWifiOnly(value))),
        if(jobs.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:40),child:Center(child:Text('No downloads yet. Open a title to download authorized media.'))),
        for(final job in jobs)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(offlineTitle(job),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600)),
          const SizedBox(height:4),Text(offlineState(job)),
          if(_showProgress(job))...[const SizedBox(height:8),LinearProgressIndicator(value:job.progress)],
          Wrap(spacing:8,children:[
            if(job.status==OfflineStatus.complete)TextButton.icon(
              icon:openingId==job.id?const SizedBox.square(dimension:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.play_arrow),
              label:Text(openingId==job.id?'Checking download…':'Play offline'),
              onPressed:openingId==null?()=>unawaited(openDownload(job)):null),
            if(job.status==OfflineStatus.complete)TextButton.icon(icon:const Icon(Icons.verified_outlined),label:const Text('Verify file'),
              onPressed:openingId==null?()=>unawaited(verifyDownload(job)):null),
            if(job.status==OfflineStatus.queued||job.status==OfflineStatus.resolving||job.status==OfflineStatus.downloading)
              TextButton.icon(onPressed:()=>manager.pause(job),icon:const Icon(Icons.pause),label:const Text('Pause')),
            if(job.status==OfflineStatus.failed||job.status==OfflineStatus.paused)
              TextButton.icon(onPressed:manager.busy(job)?null:()=>saveAction(context,()=>manager.resume(job)),icon:const Icon(Icons.play_arrow),label:const Text('Resume')),
            TextButton.icon(onPressed:openingId==job.id?null:()=>remove(context,job),icon:const Icon(Icons.delete_outline),
              label:Text(job.status==OfflineStatus.complete?'Delete':'Cancel')),
          ])
        ]))),
      ]);
    });
    return widget.standalone?Scaffold(appBar:AppBar(title:const Text('Downloads')),body:body):body;
  }
}

Future<void> playAndroidOffline(BuildContext context,String path,OfflineJob job,
    {required NativeEngine engine,required SharedPreferences prefs}) async{
  await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>OfflineCinemaPlayer(
    path:path,title:offlineTitle(job),resumeKey:'isme.offline.resume.${job.id}',engine:engine,prefs:prefs)));
}

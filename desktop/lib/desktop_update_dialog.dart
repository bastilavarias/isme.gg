import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'desktop_style.dart';
import 'desktop_updates.dart';

/// The caller opens this only on the home route, never over active playback.
class DesktopUpdateDialog extends StatefulWidget{
  const DesktopUpdateDialog({super.key,required this.release,required this.canInstall});
  final DesktopRelease release;
  final bool canInstall;
  @override State<DesktopUpdateDialog> createState()=>_DesktopUpdateDialogState();
}
class _DesktopUpdateDialogState extends State<DesktopUpdateDialog>{
  http.Client? client;
  bool busy=false,cancelled=false;
  int received=0,total=0;
  String? error;
  Future<void> download()async{
    if(busy)return;
    setState((){busy=true;cancelled=false;received=0;total=widget.release.bytes??0;error=null;});
    final api=http.Client();
    client=api;
    Directory? directory;
    bool handedOff=false;
    try{
      directory=await Directory.systemTemp.createTemp('ismegg-update-');
      final file=await DesktopUpdates.download(widget.release,directory,client:api,
        cancelled:()=>cancelled||!mounted,progress:(bytes,size){
          if(!mounted)return;
          if(total!=size||bytes==size||(bytes*100~/size)!=(received*100~/size)){
            setState((){received=bytes;total=size;});
          }
        });
      if(!mounted||cancelled)return;
      await DesktopUpdates.verifySigner(file);
      if(!mounted||cancelled)return;
      handedOff=true;
      Navigator.pop(context,file);
    }catch(_){
      if(mounted&&!cancelled)setState(()=>error='Could not download or verify the installer. Please retry.');
    }finally{
      api.close();client=null;
      if(!handedOff&&directory!=null){
        try{await directory.delete(recursive:true);}catch(_){}
      }
      if(mounted){
        setState(()=>busy=false);
      }
    }
  }
  void cancel(){
    if(busy){cancelled=true;client?.close();setState((){});}
    else{return;}
  }
  @override void dispose(){cancelled=true;client?.close();super.dispose();}
  @override Widget build(BuildContext context)=>PopScope(canPop:false,child:AlertDialog(
    constraints:const BoxConstraints(maxWidth:440),scrollable:true,
    title:Column(children:[
      const Icon(Icons.system_update_alt,size:42,color:DesktopStyle.accent),
      const SizedBox(height:12),
      const Text('Update required',textAlign:TextAlign.center),
      const SizedBox(height:6),
      Text('isme.gg Desktop · v${widget.release.version}',style:const TextStyle(fontSize:13,color:DesktopStyle.muted)),
    ]),
    content:SizedBox(width:400,child:Column(mainAxisSize:MainAxisSize.min,children:[
      if(widget.canInstall)...[
        const Text('Update isme.gg to continue. Your library, settings and watch history will be kept.',textAlign:TextAlign.center),
        if(DesktopUpdates.signer.isEmpty)...[
          const SizedBox(height:12),
          const Text('This build uses a checksum-verified installer. Windows may ask you to confirm installation.',textAlign:TextAlign.center,style:TextStyle(fontSize:12,color:DesktopStyle.muted)),
        ],
      ]else const Text('Update isme.gg to continue. Open the official GitHub release to download the Windows installer manually, then restart the app.',textAlign:TextAlign.center),
      if(busy)...[
        const SizedBox(height:18),
        LinearProgressIndicator(value:total>0?received/total:null),
        const SizedBox(height:8),
        Text(cancelled?'Cancelling…':received==total&&total>0?'Verifying update…':
          'Downloading… ${total>0?(received*100/total).floor():0}%'),
      ],
      if(error!=null)...[
        const SizedBox(height:12),Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ],
    ])),
    actions:[
      if(busy)TextButton(onPressed:cancelled?null:cancel,child:const Text('Cancel download')),
      FilledButton(onPressed:busy?null:widget.canInstall?download:()async{
        try{if(!await launchUrl(widget.release.url,mode:LaunchMode.externalApplication))throw StateError('Could not open release');}
        catch(_){if(mounted)setState(()=>error='Could not open the official release. Please retry.');}
      },
        child:Text(widget.canInstall?'Update now':'View release')),
    ],
  ));
}

class DesktopRequiredCheckDialog extends StatefulWidget{
  const DesktopRequiredCheckDialog({super.key});
  @override State<DesktopRequiredCheckDialog> createState()=>_DesktopRequiredCheckDialogState();
}
class _DesktopRequiredCheckDialogState extends State<DesktopRequiredCheckDialog>{
  bool busy=false;
  String? error;
  @override void initState(){super.initState();WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)check();});}
  Future<void> check()async{
    if(busy)return;
    setState((){busy=true;error=null;});
    try{
      final release=await DesktopUpdates.check();
      if(mounted)Navigator.pop(context,release);
    }catch(_){if(mounted)setState(()=>error='Connect to the internet and retry.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:false,child:AlertDialog(
    title:const Text('Update required'),
    content:Text(busy?'Checking the official update…':error??'A previously detected update is required.'),
    actions:[FilledButton(onPressed:busy?null:check,child:const Text('Retry'))],
  ));
}

class DesktopUpdateSuccessDialog extends StatefulWidget{
  const DesktopUpdateSuccessDialog({super.key,required this.version,required this.acknowledge});
  final String version;
  final Future<void> Function() acknowledge;
  @override State<DesktopUpdateSuccessDialog> createState()=>_DesktopUpdateSuccessDialogState();
}
class _DesktopUpdateSuccessDialogState extends State<DesktopUpdateSuccessDialog>{
  bool busy=false;
  String? error;
  Future<void> confirm()async{
    if(busy)return;
    setState((){busy=true;error=null;});
    try{
      await widget.acknowledge();
      if(mounted)Navigator.pop(context);
    }catch(_){if(mounted)setState((){busy=false;error='Could not save. Please try again.';});}
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:false,child:AlertDialog(
    constraints:const BoxConstraints(maxWidth:440),scrollable:true,
    title:Column(children:[
      const Icon(Icons.check_circle_outline,size:44,color:DesktopStyle.accent),
      const SizedBox(height:8),
      const Text("You're up to date!",textAlign:TextAlign.center),
      const SizedBox(height:4),
      Text('Successfully updated to v${widget.version}',textAlign:TextAlign.center,
        style:const TextStyle(fontSize:13,color:DesktopStyle.muted)),
    ]),
    content:SizedBox(width:400,child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('Enjoy watching on isme.gg.',textAlign:TextAlign.center),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])),
    actions:[SizedBox(width:double.infinity,child:FilledButton(
      autofocus:true,onPressed:busy?null:confirm,child:Text(busy?'Saving…':'Continue watching')))],
  ));
}

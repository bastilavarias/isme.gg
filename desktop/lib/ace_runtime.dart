import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:http/http.dart' as http;

enum AceRuntimeStatus { ready, missing, failed, unsupported }

/// Launch the private, locally prepared Windows engine on demand, or reuse
/// an existing official installation. Never execute paths from a playlist.
class AceRuntime {
  AceRuntime._();
  static Future<AceRuntimeStatus>? _starting;
  static const portableArchiveHash='8171aff1be7bb0b8b3eab7627ee41b45928893a581315fe3c08254fe5e8a57f0';

  static String? portableRoot(String? localAppData){
    if(localAppData==null||!RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(localAppData))return null;
    final root=localAppData.replaceAll('/',r'\').replaceFirst(RegExp(r'\\+$'),'');
    if(root.split(r'\').any((part)=>part=='.'||part=='..'))return null;
    return '$root\\ismegg\\dependencies\\ace\\portable-3.2.8';
  }

  static List<String> portableArgs(String root)=>[
    '--client-console','--http-port','6878',
    '--state-dir','$root\\state','--cache-dir','$root\\cache',
    '--cache-max-bytes','1073741824',
  ];

  static Future<bool> _prepared(String root)async{
    try{
      final marker=File('$root\\.archive-hash');
      if(!await marker.exists()||(await marker.readAsString()).trim()!=portableArchiveHash)return false;
      for(final name in ['ace_console.exe','python38.dll','vcruntime140.dll','engine_version.json','acestream.conf']){
        if(!await File('$root\\engine\\$name').exists())return false;
      }
      for(final name in ['lib','python-libs','data','webui']){
        if(!await Directory('$root\\engine\\$name').exists())return false;
      }
      final version=jsonDecode(await File('$root\\engine\\engine_version.json').readAsString());
      return version is Map&&version['version_name']=='3.2.8';
    }catch(_){return false;}
  }

  static Future<bool> reachable()async{
    try{
      final socket=await Socket.connect(InternetAddress.loopbackIPv4,6878,
        timeout:const Duration(seconds:1));
      socket.destroy();
      return true;
    }catch(_){return false;}
  }

  static bool validVersion(Object? data){
    if(data is! Map||data['error']!=null)return false;
    final result=data['result'];
    return result is Map&&result['code'] is int&&result['version'] is String&&
      (result['version'] as String).isNotEmpty&&['win32','linux','android'].contains(result['platform']);
  }

  static Future<bool> healthy()async{
    final client=http.Client();
    try{
      final request=http.Request('GET',Uri.parse('http://127.0.0.1:6878/webui/api/service?method=get_version'))
        ..followRedirects=false;
      final response=await client.send(request).timeout(const Duration(seconds:2));
      if(response.statusCode!=200)return false;
      final bytes=<int>[];
      await for(final chunk in response.stream.timeout(const Duration(seconds:2))){
        if(bytes.length+chunk.length>16384)return false;
        bytes.addAll(chunk);
      }
      return validVersion(jsonDecode(utf8.decode(bytes)));
    }catch(_){return false;}
    finally{client.close();}
  }

  static List<String> engineCandidates(String? registered,String? appData,{bool console=false}){
    final paths=<String>{};
    void add(String? root){
      final path=root?.trim();
      // Only absolute local drive paths; do not execute from PATH or UNC.
      if(path==null||!RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(path))return;
      final clean=path.replaceAll('/',r'\').replaceFirst(RegExp(r'\\+$'),'');
      if(clean.split(r'\').any((part)=>part=='.'||part=='..'))return;
      final executable=console?'ace_console.exe':'ace_engine.exe';
      paths.add('$clean\\engine\\$executable');
      paths.add('$clean\\$executable');
    }
    add(registered);
    if(appData!=null&&appData.isNotEmpty)add('$appData\\ACEStream');
    return paths.toList(growable:false);
  }

  static Future<String?> _registeredPath()async{
    try{
      final systemRoot=Platform.environment['SystemRoot'];
      if(systemRoot==null)return null;
      final reg='$systemRoot\\System32\\reg.exe';
      final result=await Process.run(reg,['query',r'HKCU\Software\ACEStream','/v','InstallDir'])
        .timeout(const Duration(seconds:3));
      if(result.exitCode!=0)return null;
      final match=RegExp(r'^\s*InstallDir\s+REG_SZ\s+(.+?)\s*$',multiLine:true)
        .firstMatch(result.stdout.toString());
      return match?.group(1);
    }catch(_){return null;}
  }

  static Future<AceRuntimeStatus> ensureReady(){
    return _starting??=_start().whenComplete(()=>_starting=null);
  }

  static Future<AceRuntimeStatus> _start()async{
    if(await reachable())return await healthy()?AceRuntimeStatus.ready:AceRuntimeStatus.failed;
    if(!Platform.isWindows)return AceRuntimeStatus.unsupported;
    final root=portableRoot(Platform.environment['LOCALAPPDATA']);
    if(root!=null&&await _prepared(root)){
      try{
        await Directory('$root\\state').create(recursive:true);
        await Directory('$root\\cache').create(recursive:true);
        final path='$root\\engine\\ace_console.exe';
        if(await _launch(path,portableArgs(root)))return AceRuntimeStatus.ready;
      }catch(_){}
      // Do not start a second engine if the private process failed or bound
      // the port without becoming healthy. Report the failure to the user.
      return AceRuntimeStatus.failed;
    }
    final registered=await _registeredPath();
    final appData=Platform.environment['APPDATA'];
    final candidates=[...engineCandidates(registered,appData,console:true),...engineCandidates(registered,appData)];
    for(final path in candidates){
      if(!await File(path).exists())continue;
      final args=path.toLowerCase().endsWith('ace_console.exe')?['--client-console']:<String>[];
      return await _launch(path,args)?AceRuntimeStatus.ready:AceRuntimeStatus.failed;
    }
    return AceRuntimeStatus.missing;
  }

  static Future<bool> _launch(String path,List<String> args)async{
    Process? process;
    try{
      if(await reachable())return await healthy();
      process=await Process.start(path,args,workingDirectory:File(path).parent.path,
        mode:ProcessStartMode.detached);
      final deadline=DateTime.now().add(const Duration(seconds:35));
      while(DateTime.now().isBefore(deadline)){
        if(await healthy())return true;
        await Future<void>.delayed(const Duration(milliseconds:500));
      }
    }catch(_){}
    // Only stop the process we launched ourselves, never an existing engine.
    try{process?.kill();}catch(_){}
    return false;
  }
}

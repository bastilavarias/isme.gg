import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:http/http.dart' as http;

enum AceRuntimeStatus { ready, missing, failed, unsupported }

/// Launch the vendor-installed Windows engine on demand. Never download
/// or execute unverified executables from a remote directory or playlist.
class AceRuntime {
  AceRuntime._();
  static Future<AceRuntimeStatus>? _starting;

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
    final registered=await _registeredPath();
    final appData=Platform.environment['APPDATA'];
    final candidates=[...engineCandidates(registered,appData,console:true),...engineCandidates(registered,appData)];
    for(final path in candidates){
      if(!await File(path).exists())continue;
      try{
        // Retain the vendor's normal startup, UI and settings.
        final args=path.toLowerCase().endsWith('ace_console.exe')?['--client-console']:<String>[];
        await Process.start(path,args,workingDirectory:File(path).parent.path,
          mode:ProcessStartMode.detached);
        for(var i=0;i<20;i++){
          if(await healthy())return AceRuntimeStatus.ready;
          await Future<void>.delayed(const Duration(milliseconds:500));
        }
      }catch(_){}
      // Avoid starting multiple copies of the same installed engine.
      return AceRuntimeStatus.failed;
    }
    return AceRuntimeStatus.missing;
  }
}

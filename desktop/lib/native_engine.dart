import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:http/http.dart' as http;

/// One private child process per playback. No remote media server.
class DesktopNativeEngine {
  final _client=http.Client();
  Process? _process;
  Directory? _cache;
  Uri? _origin;
  String _token='';
  bool _closed=false;
  Map<String,String> get headers=>{'x-isme-token':_token};
  bool get connected=>_origin!=null&&!_closed;

  static Directory engineDirectory()=>resolveEngineDirectory(
    configuredPath:Platform.environment['ISME_DESKTOP_ENGINE'],
    executableDirectory:File(Platform.resolvedExecutable).parent,
    workingDirectory:Directory.current,
  );

  /// Flutter's Windows runner may have a different current directory than
  /// the launcher. Walk up from both locations and only prefer valid engines.
  static Directory resolveEngineDirectory({String? configuredPath,
    required Directory executableDirectory,required Directory workingDirectory}){
    final sep=Platform.pathSeparator;
    final bundled=Directory('${executableDirectory.path}${sep}engine');
    final candidates=<Directory>[
      if(configuredPath!=null&&configuredPath.isNotEmpty)Directory(configuredPath),
      bundled,
    ];
    for(final start in [executableDirectory,workingDirectory]){
      var dir=start.absolute;
      for(var depth=0;depth<12;depth++){
        candidates.add(Directory('${dir.path}${sep}native-engine${sep}target'));
        candidates.add(Directory('${dir.path}${sep}desktop${sep}native-engine${sep}target'));
        final parent=dir.parent;
        if(parent.path==dir.path)break;
        dir=parent;
      }
    }
    for(final candidate in candidates){
      if(isPrepared(candidate))return candidate.absolute;
    }
    return candidates.first.absolute;
  }
  static File nativeLibrary(Directory dir){
    final sep=Platform.pathSeparator;
    final relative=Platform.isWindows?'x86_64/libtorrent4j.dll':
      Platform.isMacOS?'arm64/libtorrent4j.dylib':'x86_64/libtorrent4j.so';
    return File('${dir.absolute.path}${sep}native${sep}lib${sep}${relative.replaceAll('/',sep)}');
  }
  static bool isPrepared(Directory dir){
    final sep=Platform.pathSeparator;
    return File('${dir.path}${sep}classes${sep}gg${sep}isme${sep}desktop${sep}DesktopServer.class').existsSync()&&
      Directory('${dir.path}${sep}dependency').existsSync()&&nativeLibrary(dir).existsSync();
  }
  static bool get available=>isPrepared(engineDirectory());
  static String _javaExecutable(Directory dir) {
    final sep = Platform.pathSeparator;
    final runtime=File('${dir.path}${sep}runtime${sep}bin${sep}${Platform.isWindows?'java.exe':'java'}');
    final javaHome=Platform.environment['JAVA_HOME'];
    final installed=javaHome==null?null:File('$javaHome${sep}bin${sep}${Platform.isWindows?'java.exe':'java'}');
    return runtime.existsSync()?runtime.path:installed!=null&&installed.existsSync()?installed.path:'java';
  }

  /// Metadata-only child process. No torrent session, cache directory or decoder.
  static Future<String> checkAvailability(String id, String title, {String episode = '',String year=''}) async {
    if (!RegExp(r'^imdb:tt[0-9]{7,10}$').hasMatch(id) || title.length > 512) {
      return 'unverified';
    }
    final imdb = id.substring(5);
    if (episode.isNotEmpty &&
        !RegExp('^$imdb:[0-9]{1,5}:[0-9]{1,5}\$').hasMatch(episode)) {
      return 'unverified';
    }
    final dir = engineDirectory().absolute;
    final sep = Platform.pathSeparator;
    final classes = '${dir.path}${sep}classes';
    final entryPoint = ['gg', 'isme', 'desktop', 'AvailabilityCheck.class'].join(sep);
    if (!File('$classes$sep$entryPoint').existsSync()) return 'unverified';

    Process? process;
    final elapsed = Stopwatch()..start();
    try {
      process = await Process.start(_javaExecutable(dir), [
        '-XX:+UseSerialGC',
        '-XX:ActiveProcessorCount=2',
        '-Xms8m',
        '-Xmx64m',
        '-cp', '$classes${Platform.isWindows ? ';' : ':'}${dir.path}${sep}dependency${sep}*',
        'gg.isme.desktop.AvailabilityCheck', episode.isEmpty ? imdb : episode, title, year,
      ]);
      final result = await Future.wait<Object>([
        process.exitCode,
        process.stdout.transform(const Utf8Decoder(allowMalformed: true)).join(),
        process.stderr.drain<int>(0),
      ]).timeout(const Duration(milliseconds: 4500) - elapsed.elapsed);
      return result[0] == 0 ? (result[1] as String).trim() : 'unverified';
    } catch (_) {
      if (process != null) {
        process.kill(ProcessSignal.sigkill);
        await process.exitCode;
      }
      return 'unverified';
    }
  }
  Future<void> connect()async{
    if(_closed)throw StateError('Engine closed');
    final dir=engineDirectory().absolute,sep=Platform.pathSeparator;
    if(!available)throw StateError('Desktop native engine has not been prepared.');
    final cache=await Directory.systemTemp.createTemp('isme-session-');
    _cache=cache;
    if(_closed){await cache.delete(recursive:true);throw StateError('Engine closed');}
    final rng=Random.secure();
    _token=List.generate(32,(_)=>rng.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    try{
      final rulesUrl = const String.fromEnvironment(
        'ISME_SOURCE_RULES_URL',
        defaultValue: 'https://isme-sources.techisnotconstant.shop/v1/source-rules',
      );
      final process=await Process.start(_javaExecutable(dir),[
        '-Dlibtorrent4j.jni.path=${nativeLibrary(dir).path}',
        '-cp','${dir.path}${sep}classes${Platform.isWindows?';':':'}${dir.path}${sep}dependency${sep}*',
        'gg.isme.desktop.DesktopServer',
      ],environment:{
        'ISME_DESKTOP_TOKEN':_token,
        'ISME_DESKTOP_CACHE':cache.path,
        if(rulesUrl.isNotEmpty)'ISME_SOURCE_RULES_URL':rulesUrl,
      });
      _process=process;
      if(_closed){process.kill();await process.exitCode;try{await cache.delete(recursive:true);}catch(_){}throw StateError('Engine closed');}
      unawaited(process.stderr.drain<void>());
      unawaited(process.exitCode.then<void>((_) { if(identical(_process,process)) _origin=null; }));
      final handshake=Completer<Map<String,dynamic>>();
      final output=process.stdout.transform(utf8.decoder).transform(const LineSplitter());
      output.listen((line){
        if(handshake.isCompleted)return;
        try{
          final value=jsonDecode(line);
          if(value is Map<String,dynamic>&&value['protocol']==1)handshake.complete(value);
        }catch(_){}
      },onError:(Object error){if(!handshake.isCompleted)handshake.completeError(error);},
        onDone:(){if(!handshake.isCompleted)handshake.completeError(StateError('Native engine exited'));});
      final data=await handshake.future.timeout(const Duration(seconds:20));
      final port=data['port'];
      if(port is! int||port<1||port>65535||_closed)throw StateError('Invalid engine connection');
      _origin=Uri(scheme:'http',host:'127.0.0.1',port:port);
    }catch(_){await close();rethrow;}
  }
  Future<Map<String,dynamic>> request(String path,{Map<String,dynamic>? body,Duration timeout=const Duration(seconds:12)})async{
    if(!connected)throw StateError('Engine disconnected');
    final origin=_origin!;
    final uri=origin.resolve(path);
    if(uri.origin!=origin.origin||!uri.path.startsWith('/api/'))throw StateError('Invalid engine endpoint');
    final response=await (body==null?_client.get(uri,headers:headers):
      _client.post(uri,headers:{...headers,'content-type':'application/json'},body:jsonEncode(body)))
      .timeout(timeout);
    if(response.statusCode!=200)throw StateError('Native engine request failed');
    return jsonDecode(response.body) as Map<String,dynamic>;
  }
  Uri streamUri(String path){
    final uri=_origin!.resolve(path);
    if(uri.origin!=_origin!.origin||uri.path!='/stream/video')throw StateError('Invalid stream');
    return uri;
  }
  Future<void> close()async{
    if(_closed)return;
    _closed=true;_client.close();
    final process=_process;
    if(process!=null){
      try{await process.stdin.close().timeout(const Duration(seconds:2));}catch(_){}
      try{await process.exitCode.timeout(const Duration(seconds:5));}
      on TimeoutException{
        process.kill();
        try{await process.exitCode.timeout(const Duration(seconds:5));}
        on TimeoutException{return;} // Never remove a live child's cache.
      }
    }
    final cache=_cache;
    if(cache!=null){try{await cache.delete(recursive:true);}catch(_){}}
  }
}

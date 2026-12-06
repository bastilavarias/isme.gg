import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'engine.dart';
import 'media_identity.dart';
import 'offline_downloads.dart';

/// Bounded range reader. The origin is always a private engine endpoint,
/// never an external video URL or redirect.
class OfflineRangeReader {
  final http.Client client;
  final Uri origin;
  final Map<String,String> headers;
  final Uri stream;
  OfflineRangeReader(this.client,this.origin,this.headers,String path):stream=origin.resolve(path){
    if(origin.scheme!='http'||origin.host!='127.0.0.1'||stream.origin!=origin.origin||
        stream.path!='/stream/video'||!RegExp(r'^[0-9]+$').hasMatch(stream.queryParameters['session']??'')){
      throw const OfflineException('Invalid local media endpoint.');
    }
  }
  Future<Uint8List> read(int start,int end,int total)async{
    if(start<0||end<start||end>=total||end-start+1>OfflineDownloads.blockBytes){
      throw const OfflineException('Invalid media byte range.');
    }
    final req=http.Request('GET',stream)..followRedirects=false
      ..headers.addAll({...headers,'Range':'bytes=$start-$end','Accept-Encoding':'identity'});
    final response=await client.send(req).timeout(const Duration(seconds:45));
    final expected=end-start+1;
    if(response.statusCode!=206||response.contentLength!=expected||
        response.headers['content-range']!='bytes $start-$end/$total'){
      await response.stream.listen((_){ }).cancel();
      throw const OfflineException('Invalid media byte range response.');
    }
    final data=BytesBuilder(copy:false);
    await for(final chunk in response.stream.timeout(const Duration(seconds:45))){
      if(data.length+chunk.length>expected)throw const OfflineException('Unexpected media bytes.');
      data.add(chunk);
    }
    if(data.length!=expected)throw const OfflineException('Incomplete verified media range.');
    return data.takeBytes();
  }
}

/// Retry only transient failures of the same verified byte range. Never retry
/// malformed identity/range metadata or append a partially returned block.
Future<Uint8List> retryOfflineRange(Future<Uint8List> Function() read,bool Function() closed,
    {Future<void> Function(Duration)? delay})async{
  for(var attempt=0;attempt<3;attempt++){
    if(closed())throw const OfflineException('Transfer stopped.');
    try{return await read();}
    catch(error){
      final retryable=error is TimeoutException||error is SocketException||error is http.ClientException||
        (error is OfflineException&&error.message=='Incomplete verified media range.');
      if(!retryable)rethrow;
      if(closed())throw const OfflineException('Transfer stopped.');
      if(attempt==2)throw const OfflineException('Media data timed out. Verified progress saved; resume to retry.');
      final wait=Duration(seconds:attempt+1);
      if(delay==null){await Future<void>.delayed(wait);}else{await delay(wait);}
    }
  }
  throw StateError('Unreachable range retry');
}

OfflineReady offlineReady(Map<String,dynamic> state){
  final bytes=state['bytes'],identity=state['fileIdentity'],storage=state['storage'];
  final name=state['fileName'];
  if(bytes is! int||identity is! String||storage is! Map||name is! String){
    throw const OfflineException('Media file metadata is unavailable.');
  }
  final extension=name.split('.').last.toLowerCase();
  final available=storage['availableBytes'];
  if(available is! int||!OfflineDownloads.validExtension(extension)){
    throw const OfflineException('Unsupported media or storage information.');
  }
  final selected=state['selectedSource'];
  final rows=state['sources'];
  OfflineSource? source;
  if(rows is List&&selected is int){
    for(final row in rows){
      if(row is Map&&row['index']==selected){source=OfflineSource.fromJson(row);break;}
    }
  }
  return OfflineReady(identity,extension,bytes,available,source:source,fileName:name);
}

/// A view-only client. The application-scoped worker is the sole owner of
/// downloads.json, partial files and the native transfer session.
class AndroidOfflineLibrary extends OfflineLibrary {
  static const channel=MethodChannel('gg.isme/offline_ui');
  final NativeEngine? engine;
  AndroidOfflineLibrary({this.engine});
  @override bool get supportsSources=>engine!=null&&!engine!.tv;
  bool _sharedMedia=false;
  @override bool get supportsPublication=>_sharedMedia;
  @override Future<void> publish(OfflineJob job)async{await _call('publish',{'id':job.id},const Duration(minutes:15));}
  @override Future<List<OfflineSource>> sources(Movie movie,String episode)async{
    final native=engine;
    if(native==null||native.tv)return [];
    final result=await native.json('/api/offline-sources',body:native.offlineRequest(movie));
    return OfflineSource.list(result['sources']);
  }
  List<OfflineJob> _jobs=[];
  String? _activeId;
  bool _wifiOnly=true,_disposed=false,_polling=false;
  int _revision=-1;
  Timer? _timer;
  final _pending=<Completer<String?>,Timer>{};
  @override List<OfflineJob> get jobs=>List.unmodifiable(_jobs);
  @override OfflineJob? get active=>_jobs.where((j)=>j.id==_activeId).firstOrNull;
  @override bool get wifiOnly=>_wifiOnly;
  @override bool get mobile=>true;
  @override int get usedBytes=>_jobs.fold(0,(n,j)=>n+j.received);
  @override bool busy(OfflineJob job)=>job.id==_activeId;
  @override bool contains(Movie movie,String episode)=>_jobs.any((j)=>j.movie.id==movie.id&&j.episode==episode);
  Future<Map<String,dynamic>> _call(String method,[Map<String,dynamic> args=const {},Duration deadline=const Duration(seconds:90)])async{
    if(_disposed)throw const OfflineException('Downloads view closed.');
    try{
      final pending=Completer<String?>();
      _pending[pending]=Timer(deadline,(){
        if(!pending.isCompleted)pending.completeError(TimeoutException('Download worker deadline'));
      });
      unawaited(channel.invokeMethod<String>(method,jsonEncode(args)).then<void>((value){
        if(!pending.isCompleted)pending.complete(value);
      },onError:(Object error,StackTrace stack){
        if(!pending.isCompleted)pending.completeError(error,stack);
      }));
      final String? raw;
      try{raw=await pending.future;}finally{_pending.remove(pending)?.cancel();}
      final response=jsonDecode(raw!) as Map<String,dynamic>;
      if(response['snapshot'] case final Map<String,dynamic> snapshot){
        _apply(snapshot);
      }
      return response;
    }on PlatformException catch(error){
      throw OfflineException(error.message??'Download service unavailable.');
    }on TimeoutException{
      throw const OfflineException('Download service is not responding. Reopen Downloads and retry.');
    }
  }
  void _apply(Map<String,dynamic> snapshot){
    if(_disposed)return;
    final revision=snapshot['revision'] as int;
    if(revision<=_revision)return;
    final next=<OfflineJob>[];
    for(final row in (snapshot['jobs'] as List).cast<Map<String,dynamic>>()){
      final job=OfflineJob.fromJson(row);
      job.status=OfflineStatus.values.byName(row['status'] as String);
      job.received=row['received'] as int;
      job.speed=(row['speed'] as num).toDouble();
      job.error=row['error'] as String;
      job.publishing=row['publishing']==true;
      next.add(job);
    }
    _revision=revision;
    _sharedMedia=snapshot['sharedMedia']==true;
    _jobs=next;
    _activeId=snapshot['active'] as String?;
    _wifiOnly=snapshot['wifiOnly']==true;
    notifyListeners();
  }
  Future<void> refresh()async{await _call('snapshot');}
  Future<void> _poll()async{
    if(_polling||_disposed)return;
    _polling=true;
    try{await refresh();}catch(_){/* Retain last known state. */}
    finally{_polling=false;}
  }
  void setVisible(bool visible){
    _timer?.cancel();_timer=null;
    if(visible&&!_disposed){
      unawaited(_poll());
      _timer=Timer.periodic(const Duration(seconds:1),(_)=>unawaited(_poll()));
    }
  }
  @override Future<void> enqueue(Movie movie,{String episode='',OfflineSource? source})async{
    await enqueueBatch([(movie,episode)],selections:{if(source!=null)(movie.id,episode):source});
  }
  @override Future<int> enqueueBatch(Iterable<(Movie,String)> items,{OfflineSelections selections=const {}})async=>(await _call('enqueue',{
    'items':[for(final item in items){'movie':item.$1.toJson(),'episode':item.$2,
      if(selections[(item.$1.id,item.$2)] case final OfflineSource source)'source':source.toJson()}]
  }))['count'] as int;
  @override Future<void> setWifiOnly(bool value)async{await _call('wifi',{'value':value});}
  @override Future<void> pause(OfflineJob job)async{await _call('pause',{'id':job.id});}
  @override Future<void> resume(OfflineJob job)async{await _call('resume',{'id':job.id});}
  @override Future<void> pauseAll()async{await _call('pauseAll');}
  @override Future<void> resumeAll()async{await _call('resumeAll');}
  @override Future<void> remove(OfflineJob job)async{await _call('remove',{'id':job.id});}
  @override Future<String?> playablePath(OfflineJob job)async=>(await _call('play',{'id':job.id}))['path'] as String?;
  @override void dispose(){
    if(_disposed)return;
    _disposed=true;_timer?.cancel();
    for(final entry in _pending.entries){
      entry.value.cancel();
      if(!entry.key.isCompleted)entry.key.completeError(const OfflineException('Downloads view closed.'));
    }
    _pending.clear();
    super.dispose();
  }
}

/// Root entry point of the independent Flutter engine. No Activity, widget tree,
/// or UI lifecycle is required for the verified queue to keep running.
Future<void> runAndroidOfflineWorker()async{
  WidgetsFlutterBinding.ensureInitialized();
  const commands=MethodChannel('gg.isme/offline_worker');
  try{
    final engine=NativeEngine();
    final credential=await AndroidOfflineTransfer.channel.invokeMethod<String>('credential')??'';
    engine.configureProviders('PH',credential);
    final manager=await AndroidOfflineTransfer.createWorker(engine);
    var revision=0;
    manager.addListener(()=>revision++);
    Map<String,dynamic> snapshot()=>{'revision':revision,'active':manager.active?.id,
      'wifiOnly':manager.wifiOnly,'sharedMedia':manager.supportsPublication,'jobs':[for(final job in manager.jobs){
        ...job.toJson(),'received':job.received,'speed':job.speed,'error':job.error,'publishing':job.publishing,
      }]};
    commands.setMethodCallHandler((call)async{
      try{
        final args=jsonDecode(call.arguments as String) as Map<String,dynamic>;
        final job=manager.jobs.where((j)=>j.id==args['id']).firstOrNull;
        final response=<String,dynamic>{};
        switch(call.method){
          case 'snapshot':break;
          case 'enqueue':
            final items=<(Movie,String)>[];
            final selections=< (String,String),OfflineSource>{};
            for(final row in (args['items'] as List).cast<Map<String,dynamic>>()){
              final movie=Movie.fromJson(row['movie'] as Map<String,dynamic>),episode=row['episode'] as String;
              items.add((movie,episode));
              final source=OfflineSource.fromJson(row['source']);
              if(source!=null)selections[(movie.id,episode)]=source;
              else if(row['source']!=null)throw const OfflineException('Invalid download source.');
            }
            response['count']=manager.enqueueBatch(items,selections:selections);break;
          case 'wifi':manager.setWifiOnly(args['value']==true);break;
          case 'pause':if(job!=null)manager.pause(job);break;
          case 'resume':if(job!=null)manager.resume(job);break;
          case 'pauseAll':manager.pauseAll();break;
          case 'resumeAll':manager.resumeAll();break;
          case 'remove':if(job!=null)await manager.remove(job);break;
          case 'publish':if(job!=null)await manager.publish(job);break;
          case 'play':response['path']=job==null?null:await manager.playablePath(job);break;
          default:throw MissingPluginException();
        }
        return jsonEncode({...response,'snapshot':snapshot()});
      }catch(error){
        throw PlatformException(code:'OFFLINE',message:error is OfflineException?error.message:'Could not complete download action.');
      }
    });
    await AndroidOfflineTransfer.channel.invokeMethod<void>('ready');
    unawaited(manager.migrateCompleted());
  }catch(_){
    await AndroidOfflineTransfer.channel.invokeMethod<void>('initError');
  }
}

class AndroidOfflinePublication implements OfflinePublication{
  static const channel=AndroidOfflineTransfer.channel;
  Map<String,dynamic> args(OfflineJob job)=>{'id':job.id,'extension':job.extension,
    'name':offlineFileName(job),'size':job.total,'digest':job.digest,'locator':job.published};
  @override Future<String> publish(OfflineJob job,File file)async{
    try{
      final uri=await channel.invokeMethod<String>('publishMedia',args(job));
      if(uri==null||!uri.startsWith('content://media/'))throw const OfflineException('Could not save to gallery.');
      return uri;
    }on PlatformException catch(error){
      throw OfflineException('${error.message??'Could not save to gallery.'} Original download retained.');
    }
  }
  @override Future<bool> readable(OfflineJob job)async=>
    await channel.invokeMethod<bool>('readMedia',args(job))==true;
  @override Future<void> delete(OfflineJob job)async{
    try{await channel.invokeMethod<void>('deleteMedia',args(job));}
    on PlatformException catch(error){throw OfflineException(error.message??'Could not delete shared video.');}
  }
}
class AndroidOfflineTransfer implements SelectableOfflineTransfer{
  static const channel=MethodChannel('gg.isme/offline');
  final NativeEngine engine;
  final _client=http.Client();
  Uri? _origin;
  String _token='';
  bool _closed=false;
  Future<void>? _connect, _starting;
  OfflineRangeReader? _reader;
  AndroidOfflineTransfer(this.engine);
  static Future<Map<String,dynamic>> info() async {
    final info = await channel.invokeMapMethod<String, dynamic>('info');
    if (info == null) throw const OfflineException('Offline storage unavailable.');
    return info;
  }
  static Future<AndroidOfflineLibrary?> create(NativeEngine engine)async{
    if(engine.tv)return null;
    final library=AndroidOfflineLibrary(engine:engine);
    try{await library.refresh();return library;}catch(_){library.dispose();rethrow;}
  }
  static Future<OfflineDownloads> createWorker(NativeEngine engine)async{
    final info=await AndroidOfflineTransfer.info();
    final path=info['path'];
    if(path is! String||path.isEmpty)throw const OfflineException('Offline storage unavailable.');
    final manager=OfflineDownloads(Directory(path),transfer:()=>AndroidOfflineTransfer(engine),
      publication:info['sharedMedia']==true?AndroidOfflinePublication():null,
      wifi:()async=>(await AndroidOfflineTransfer.info())['wifi']==true,
      beginQueue:()=>channel.invokeMethod<void>('beginQueue'),
      endQueue:()=>channel.invokeMethod<void>('endQueue'),
      onDispose:()=>channel.setMethodCallHandler(null));
    channel.setMethodCallHandler((call)async{
      if(call.method=='pauseQueue'){manager.pauseAll();return;}
      throw MissingPluginException();
    });
    final clock=Stopwatch()..start();
    manager.addListener((){
      final job=manager.active;
      if(job==null||clock.elapsedMilliseconds<1000)return;
      clock.reset();
      final queued=manager.jobs.where((j)=>j.status==OfflineStatus.queued).length;
      unawaited(channel.invokeMethod<void>('queueProgress',{
        'percent':job.progress==null?-1:(job.progress!*100).round(),'queued':queued
      }).catchError((Object _){}));
    });
    return manager;
  }
  Map<String,String> get _headers=>{'x-isme-token':_token};
  Future<Map<String,dynamic>> _request(String path,{Map<String,dynamic>? body})async{
    if(_closed||_origin==null)throw const OfflineException('Transfer stopped.');
    final uri=_origin!.resolve(path);
    final req=http.Request(body==null?'GET':'POST',uri)..followRedirects=false
      ..headers.addAll({..._headers,'content-type':'application/json'});
    if(body!=null)req.body=jsonEncode(body);
    final response=await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds:15)))
      .timeout(const Duration(seconds:15));
    if(response.statusCode!=200&&response.statusCode!=202)throw const OfflineException('Local transfer request failed.');
    return jsonDecode(response.body) as Map<String,dynamic>;
  }
  Future<void> _openConnection()async{
    final data=await channel.invokeMapMethod<String,dynamic>('connect');
    if(data==null)throw const OfflineException('Offline engine unavailable.');
    final uri=Uri.tryParse(data['origin']?.toString()??'');
    final token=data['token'];
    if(uri==null||uri.scheme!='http'||uri.host!='127.0.0.1'||token is! String||token.isEmpty){
      throw const OfflineException('Invalid local engine.');
    }
    _origin=uri;_token=token;
  }
  @override Future<OfflineReady> open(Movie movie,String episode)=>openSelected(movie,episode);
  @override Future<OfflineReady> openSelected(Movie movie,String episode,{OfflineSource? source,String identity=''})async{
    if(engine.tv||_closed)throw const OfflineException('Offline mode unavailable.');
    _connect=_openConnection();await _connect;
    if(_closed)throw const OfflineException('Transfer stopped.');
    _starting=channel.invokeMethod<void>('start',{
      ...engine.offlineRequest(movie),
      if(source!=null)'offlineKey':source.key,
      if(identity.isNotEmpty)'offlineIdentity':identity,
    });
    await _starting;
    final watch=Stopwatch()..start();
    while(!_closed&&watch.elapsed<const Duration(minutes:2)){
      final state=await _request('/api/status');
      if(state['status']=='error')throw OfflineException(source!=null||identity.isNotEmpty?'Could not prepare the saved source. Retry when available.':'Could not prepare this media.');
      if(state['status']=='ready'){
        if(!MediaIdentity.readyFor(state,movie.id))throw const OfflineException('Playback identity mismatch.');
        final ready=offlineReady(state);
        _reader=OfflineRangeReader(_client,_origin!,_headers,state['streamUrl'] as String);
        final available=await this.available();
        return OfflineReady(ready.identity,ready.extension,ready.bytes,available,source:ready.source,fileName:ready.fileName);
      }
      await Future<void>.delayed(const Duration(milliseconds:400));
    }
    throw const OfflineException('Media preparation timed out.');
  }
  @override Future<Uint8List> read(int start,int end,int total) =>
    retryOfflineRange(()=>_reader!.read(start,end,total),()=>_closed);
  @override Future<int> available()async{
    final bytes=(await info())['availableBytes'];
    return bytes is int?bytes:0;
  }
  @override Future<void> close()async{
    if(_closed)return;
    _closed=true;_client.close();
    if(engine.tv)return;
    try{await _connect;}catch(_){}
    try{await _starting;}catch(_){}
    // Wait for any connection/start request already sent on this transport.
    // The native worker is separate from the playback engine.
    try{await channel.invokeMethod<void>('stop');}catch(_){}
  }
}

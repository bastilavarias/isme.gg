import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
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
  return OfflineReady(identity,extension,bytes,available);
}

class AndroidOfflineTransfer implements OfflineTransfer{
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
  static Future<OfflineDownloads?> create(NativeEngine engine)async{
    if(engine.tv)return null;
    final info=await AndroidOfflineTransfer.info();
    final path=info['path'];
    if(path is! String||path.isEmpty)throw const OfflineException('Offline storage unavailable.');
    final manager=OfflineDownloads(Directory(path),transfer:()=>AndroidOfflineTransfer(engine),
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
  @override Future<OfflineReady> open(Movie movie,String episode)async{
    if(engine.tv||_closed)throw const OfflineException('Offline mode unavailable.');
    _connect=_openConnection();await _connect;
    if(_closed)throw const OfflineException('Transfer stopped.');
    _starting=channel.invokeMethod<void>('start',engine.offlineRequest(movie));
    await _starting;
    final watch=Stopwatch()..start();
    while(!_closed&&watch.elapsed<const Duration(minutes:2)){
      final state=await _request('/api/status');
      if(state['status']=='error')throw const OfflineException('Could not prepare this media.');
      if(state['status']=='ready'){
        if(!MediaIdentity.readyFor(state,movie.id))throw const OfflineException('Playback identity mismatch.');
        final ready=offlineReady(state);
        _reader=OfflineRangeReader(_client,_origin!,_headers,state['streamUrl'] as String);
        final available=await this.available();
        return OfflineReady(ready.identity,ready.extension,ready.bytes,available);
      }
      await Future<void>.delayed(const Duration(milliseconds:400));
    }
    throw const OfflineException('Media preparation timed out.');
  }
  @override Future<Uint8List> read(int start,int end,int total)=>_reader!.read(start,end,total);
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

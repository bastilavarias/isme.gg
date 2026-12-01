import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'ace_live.dart';

/// A playlist containing media references is a readiness hint, not proof
/// that the segments are accessible, decodable, or licensed.
enum AceManifestState { ready, waiting, invalid, denied, unexpectedHttp, connection, timeout, cancelled }

class AceManifestCheck {
  const AceManifestCheck(this.state,{this.status,this.attempt=1});
  final AceManifestState state;
  final int? status;
  final int attempt;
  bool get ready=>state==AceManifestState.ready;
  bool get retryable=>state==AceManifestState.waiting||state==AceManifestState.connection||state==AceManifestState.timeout;
  String get message {
    final detail=status==null?'':' (HTTP $status)';
    return switch(state){
      AceManifestState.ready=>'HLS playlist contains media references$detail.',
      AceManifestState.waiting=>'Ace Stream has not provided a usable playlist$detail.',
      AceManifestState.invalid=>'Ace Stream returned an invalid HLS playlist$detail.',
      AceManifestState.denied=>'Ace Stream denied the media request$detail.',
      AceManifestState.unexpectedHttp=>'Ace Stream returned an unexpected media response$detail.',
      AceManifestState.connection=>'Could not connect to the local media endpoint.',
      AceManifestState.timeout=>'The local media endpoint did not respond before the timeout.',
      AceManifestState.cancelled=>'Stream check cancelled.',
    };
  }
}

/// Check only the existing local session URL. Do not follow redirects,
/// download media segments, retry access-denied responses, or create sessions.
class AceStreamReadiness {
  AceStreamReadiness({http.Client Function()? clientFactory,
    Future<void> Function(Duration)? delay,
    this.requestTimeout=const Duration(seconds:4)})
    :_clientFactory=clientFactory??http.Client.new,
     _delay=delay??Future<void>.delayed;
  final http.Client Function() _clientFactory;
  final Future<void> Function(Duration) _delay;
  final Duration requestTimeout;

  static AceManifestState classify(String body){
    final lines=const LineSplitter().convert(body)
      .map((line)=>line.trim()).where((line)=>line.isNotEmpty).toList();
    if(lines.isEmpty)return AceManifestState.waiting;
    if(lines.first.replaceFirst('\uFEFF','')!='#EXTM3U')return AceManifestState.invalid;
    // A header-only or incomplete media/variant entry is not ready.
    var expectsUri=false;
    for(final line in lines.skip(1)){
      if(line.startsWith('#EXTINF:')||line.startsWith('#EXT-X-STREAM-INF:')){
        expectsUri=true;
      }else if(!line.startsWith('#')){
        if(expectsUri)return AceManifestState.ready;
      }
    }
    return AceManifestState.waiting;
  }

  Future<AceManifestCheck> waitForPlaylist(Uri uri,{
    bool Function()? cancelled,void Function(AceManifestCheck)? onAttempt,
  })async{
    final local=AceLiveClient.localUrl(uri.toString(),'/ace/m/');
    if(local==null)return const AceManifestCheck(AceManifestState.invalid);
    for(var attempt=1;attempt<=4;attempt++){
      if(cancelled?.call()==true)return AceManifestCheck(AceManifestState.cancelled,attempt:attempt);
      final result=await _probe(local,attempt);
      if(cancelled?.call()==true)return AceManifestCheck(AceManifestState.cancelled,attempt:attempt);
      onAttempt?.call(result);
      if(!result.retryable||attempt==4)return result;
      await _delay(Duration(milliseconds:500*attempt));
    }
    return const AceManifestCheck(AceManifestState.waiting,attempt:4);
  }

  Future<AceManifestCheck> _probe(Uri uri,int attempt)async{
    final client=_clientFactory();
    final deadline=DateTime.now().add(requestTimeout);
    AceManifestCheck result(AceManifestState state,[int? code])=>AceManifestCheck(state,status:code,attempt:attempt);
    StreamIterator<List<int>>? iterator;
    try{
      final request=http.Request('GET',uri)..followRedirects=false;
      final response=await client.send(request).timeout(requestTimeout);
      iterator=StreamIterator(response.stream);
      final code=response.statusCode;
      if(code==401||code==403)return result(AceManifestState.denied,code);
      if([202,204,404,408,429,500,502,503,504].contains(code))return result(AceManifestState.waiting,code);
      if(code!=200)return result(AceManifestState.unexpectedHttp,code);
      final body=<int>[];
      while(true){
        final remaining=deadline.difference(DateTime.now());
        if(remaining<=Duration.zero)throw TimeoutException('Playlist timeout');
        if(!await iterator.moveNext().timeout(remaining))break;
        final chunk=iterator.current;
        if(body.length+chunk.length>128*1024)return result(AceManifestState.invalid,code);
        body.addAll(chunk);
      }
      return result(classify(utf8.decode(body,allowMalformed:true)),code);
    }on TimeoutException{
      return result(AceManifestState.timeout);
    }catch(_){
      return result(AceManifestState.connection);
    }finally{
      // Close before awaiting cancellation to terminate pending HTTP reads.
      client.close();
      try{await iterator?.cancel().timeout(const Duration(milliseconds:250));}catch(_){}
    }
  }
}

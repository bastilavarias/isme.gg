import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
// The pinned upstream resolver probes the first (often muxed) representation.
// These pinned internal APIs expose the same provider response before selection.
// ignore: implementation_imports
import 'package:youtube_explode_dart/src/reverse_engineering/pages/watch_page.dart';
// ignore: implementation_imports
import 'package:youtube_explode_dart/src/videos/video_controller.dart';
import 'music_queue.dart';

typedef MusicAudioResolver=Future<Uri> Function(String id);
typedef MusicDiagnostic=void Function(String event);

class MusicResolutionFailure implements Exception {
  final String code;
  const MusicResolutionFailure(this.code);
}

String musicResolutionErrorCode(Object error){
  if(error is MusicResolutionFailure)return error.code;
  if(error is TimeoutException)return 'AUDIO_TIMEOUT';
  if(error is VideoRequiresPurchaseException)return 'AUDIO_RESTRICTED';
  final message=error.toString().toLowerCase();
  if(message.contains('403')||message.contains('forbidden'))return 'AUDIO_ACCESS_DENIED';
  if(error is VideoUnplayableException||error is VideoUnavailableException)return 'AUDIO_UNAVAILABLE';
  return 'AUDIO_RESOLUTION_FAILED';
}

bool validMusicAudioUri(Uri uri)=>uri.scheme=='https'&&
  (uri.host=='googlevideo.com'||uri.host.endsWith('.googlevideo.com'))&&
  uri.userInfo.isEmpty&&!uri.hasPort&&!uri.hasFragment&&uri.toString().length<=16384;

String _host(Uri uri){
  if(validMusicAudioUri(uri))return 'googlevideo.com';
  if(uri.host=='www.youtube.com'||uri.host=='youtube.com')return 'youtube.com';
  if(uri.host=='youtubei.googleapis.com')return uri.host;
  return 'other';
}

class _MusicHttpDiagnostics extends http.BaseClient {
  final http.Client inner;
  final String id;
  final MusicDiagnostic log;
  _MusicHttpDiagnostics(this.inner,this.id,this.log);
  @override Future<http.StreamedResponse> send(http.BaseRequest request)async{
    final host=_host(request.url);
    final stage=host=='googlevideo.com'?'audio_validation':request.method=='POST'?'provider_response':'watch_metadata';
    final watch=Stopwatch()..start();
    try{
      final response=await inner.send(request);
      log('track=$id stage=$stage host=$host method=${request.method} status=${response.statusCode} ms=${watch.elapsedMilliseconds}');
      return response;
    }catch(_){
      log('track=$id stage=$stage host=$host transport_error=true ms=${watch.elapsedMilliseconds}');
      rethrow;
    }
  }
  @override void close()=>inner.close();
}

/// Select only direct, provider-returned audio representations. No cipher
/// rewriting, other client identities, access tokens or video fallback.
/// Denial of the selected audio representation remains a hard failure.
Uri selectMusicAudio(Map<String,dynamic> response,{required String id}){
  final status=response['playabilityStatus'];
  if(status is! Map||status['status']!='OK'){
    throw const MusicResolutionFailure('AUDIO_RESTRICTED');
  }
  final details=response['videoDetails'];
  if(details is! Map||details['videoId']!=id||details['isLive']==true){
    throw const MusicResolutionFailure('AUDIO_UNAVAILABLE');
  }
  final streaming=response['streamingData'];
  final formats=streaming is Map?streaming['adaptiveFormats']:null;
  if(formats is! List)throw const MusicResolutionFailure('AUDIO_UNAVAILABLE');
  final audio=<(Uri,int,bool)>[];
  for(final item in formats){
    if(item is! Map||item['url'] is! String||item['mimeType'] is! String)continue;
    if(item.containsKey('signatureCipher')||item.containsKey('cipher')||
      item.containsKey('drmFamilies')||item.containsKey('licenseInfos'))continue;
    final mime=(item['mimeType'] as String).toLowerCase();
    final aac=mime.startsWith('audio/mp4;')&&mime.contains('mp4a');
    final opus=mime.startsWith('audio/webm;')&&mime.contains('opus');
    if(!aac&&!opus)continue;
    final uri=Uri.tryParse(item['url'] as String);
    if(uri==null||!validMusicAudioUri(uri))continue;
    final bitrate=item['bitrate'];
    audio.add((uri,bitrate is int?bitrate:0,aac));
  }
  if(audio.isEmpty)throw const MusicResolutionFailure('AUDIO_UNAVAILABLE');
  audio.sort((a,b)=>a.$3!=b.$3?(a.$3?-1:1):b.$2.compareTo(a.$2));
  return audio.first.$1;
}

Future<Uri> validateSelectedMusicAudio(Uri audio,http.Client client)async{
  if(!validMusicAudioUri(audio))throw const MusicResolutionFailure('AUDIO_UNAVAILABLE');
  final response=await client.head(audio).timeout(const Duration(seconds:10));
  if(response.statusCode==403)throw const MusicResolutionFailure('AUDIO_ACCESS_DENIED');
  if(response.statusCode==401)throw const MusicResolutionFailure('AUDIO_RESTRICTED');
  if(response.statusCode<200||response.statusCode>=300)throw const MusicResolutionFailure('AUDIO_UNAVAILABLE');
  return audio;
}

Future<Uri> resolveMusicAudio(String id,{MusicDiagnostic? diagnostic})async{
  if(!validMusicVideoId(id))throw const FormatException('Invalid track ID');
  final log=diagnostic??(_){};
  final transport=_MusicHttpDiagnostics(http.Client(),id,log);
  final client=YoutubeHttpClient(transport);
  try{
    final audio=await (()async{
      final watch=await WatchPage.get(client,id);
      // ignore: invalid_use_of_internal_member
      final controller=VideoController(client);
      // Same provider/client already used by the pinned upstream manifest resolver.
      // ignore: invalid_use_of_internal_member
      final response=await controller.getPlayerResponse(VideoId(id),YoutubeApiClient.androidSdkless,watchPage:watch);
      log('track=$id stage=playability allowed=${response.isVideoPlayable}');
      if(!response.isVideoPlayable||response.previewVideoId!=null){
        throw const MusicResolutionFailure('AUDIO_RESTRICTED');
      }
      final selected=selectMusicAudio(response.root,id:id);
      log('track=$id stage=audio_selection host=googlevideo.com selected=true');
      return validateSelectedMusicAudio(selected,client);
    })().timeout(const Duration(seconds:25));
    log('track=$id stage=resolution result=success');
    return audio;
  }catch(error){
    log('track=$id stage=resolution result=${musicResolutionErrorCode(error)}');
    rethrow;
  }finally{client.close();}
}

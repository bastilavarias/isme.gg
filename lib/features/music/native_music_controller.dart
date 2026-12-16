import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'music_queue.dart';

typedef MusicAudioResolver=Future<Uri> Function(String id);

/// Do not expose provider responses or signed URLs in UI errors.
String musicResolutionErrorCode(Object error){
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

/// Same video IDs as the existing catalog. No different provider or video fallback.
/// Only accepts an actual audio-only stream; unavailable streams fail normally.
Future<Uri> resolveMusicAudio(String id)async{
  if(!validMusicVideoId(id))throw const FormatException('Invalid track ID');
  final yt=YoutubeExplode();
  try{
    final manifest=await yt.videos.streams.getManifest(id,
      ytClients:[YoutubeApiClient.androidSdkless]).timeout(const Duration(seconds:25));
    final audio=manifest.audioOnly.where((s)=>s.fragments.isEmpty&&validMusicAudioUri(s.url)).toList();
    if(audio.isEmpty)throw StateError('No audio-only stream available');
    // Prefer the Android-supported AAC/MP4 representation, then the best audio bitrate.
    audio.sort((a,b){
      final aacA=a.audioCodec.startsWith('mp4a'),aacB=b.audioCodec.startsWith('mp4a');
      if(aacA!=aacB)return aacB?1:-1;
      return b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond);
    });
    return audio.first.url;
  }finally{yt.close();}
}

class NativeMusicState{
  final String phase,source,error;
  final List<MusicTrack> tracks;
  final int index,position,duration;
  final bool shuffle,repeat,autoplay;
  const NativeMusicState({this.phase='stopped',this.source='Music queue',this.error='',
    this.tracks=const [],this.index=0,this.position=0,this.duration=0,this.shuffle=false,this.repeat=false,this.autoplay=true});
  bool get playing=>phase=='playing';
  bool get loading=>phase=='loading';
  MusicTrack? get track=>index>=0&&index<tracks.length?tracks[index]:null;
  factory NativeMusicState.fromMap(Map<String,dynamic> data){
    final tracks=<MusicTrack>[];
    final raw=data['queue'];
    if(raw is List)for(final entry in raw.take(50)){
      if(entry is! Map||entry['id'] is! String||entry['label'] is! String||!validMusicVideoId(entry['id'] as String))continue;
      tracks.add(MusicTrack(entry['id'] as String,entry['label'] as String,channel:entry['channel'] as String? ??''));
    }
    return NativeMusicState(phase:data['phase'] as String? ??'stopped',source:data['source'] as String? ??'Music queue',
      error:data['error'] as String? ??'',tracks:List.unmodifiable(tracks),index:(data['index'] as num? ??0).toInt(),
      position:(data['position'] as num? ??0).toInt(),duration:(data['duration'] as num? ??0).toInt(),
      shuffle:data['shuffle']==true,repeat:data['repeat']==true,autoplay:data['autoplay']!=false);
  }
  Map<String,dynamic> get ui=>{'phase':phase,'source':source,'error':error,'track':track?.saved,
    'queue':tracks.map((t)=>t.saved).toList(),'index':index,'position':position,'duration':duration,'shuffle':shuffle,'repeat':repeat};
}

/// Shared service session, independent of a Now Playing route. A native service
/// owns the actual audio and queue; Dart resolves a fresh URL for each request.
class NativeMusicController extends ChangeNotifier{
  static final instance=NativeMusicController();
  static const _channel=MethodChannel('gg.isme/stream_music');
  final MusicAudioResolver resolver;
  NativeMusicController({this.resolver=resolveMusicAudio});
  NativeMusicState state=const NativeMusicState();
  Timer? _poll;
  bool _refreshing=false,_bound=false,_starting=false,_closed=false;
  int _generation=0;
  String? _pendingId;
  DateTime? _startDeadline;
  void bind(){
    if(_bound||_closed)return;
    _bound=true;
    _channel.setMethodCallHandler((call)async{
      if(call.method!='resolve')throw MissingPluginException();
      final id=call.arguments;
      if(id is! String||!validMusicVideoId(id))throw PlatformException(code:'TRACK');
      try{
        final uri=await resolver(id);
        if(!validMusicAudioUri(uri))throw const FormatException('Invalid audio stream');
        return uri.toString();
      }catch(error){throw PlatformException(code:musicResolutionErrorCode(error));}
    });
  }
  void observe(){
    bind();
    _poll??=Timer.periodic(const Duration(milliseconds:650),(_)=>unawaited(refresh()));
  }
  Future<void> start(MusicQueue queue)async{
    if(_closed)return;
    bind();observe();
    final generation=++_generation;
    _starting=true;
    _pendingId=queue.tracks[queue.selected].id;
    _startDeadline=DateTime.now().add(const Duration(seconds:8));
    state=NativeMusicState(phase:'loading',tracks:queue.tracks,index:queue.selected,source:queue.source,autoplay:queue.autoplay);
    notifyListeners();
    try{
      await _channel.invokeMethod<void>('start',{'queue':jsonEncode({
        'action':'play','value':queue.tracks[queue.selected].id,'queue':queue.tracks.map((t)=>t.saved).toList(),
        'autoplay':queue.autoplay,'source':queue.source})});
      // Service startup is asynchronous; retain the selected artwork until it owns the queue.
    }catch(_){
      if(generation==_generation&&!_closed){
        _pendingId=null;
        state=NativeMusicState(phase:'error',error:'Could not start audio. Try again.',tracks:queue.tracks,index:queue.selected,source:queue.source,autoplay:queue.autoplay);
        notifyListeners();
      }
    }finally{
      if(generation==_generation){
        _starting=false;
        await refresh();
      }
    }
  }
  Future<void> refresh()async{
    if(_closed||_refreshing||_starting)return;
    _refreshing=true;
    final generation=_generation;
    try{
      final raw=await _channel.invokeMapMethod<String,dynamic>('state');
      if(_closed||raw==null||generation!=_generation)return;
      final next=NativeMusicState.fromMap(raw);
      if(_pendingId!=null){
        if(next.track?.id==_pendingId){_pendingId=null;_startDeadline=null;}
        else if(DateTime.now().isBefore(_startDeadline!)){return;}
        else{
          _pendingId=null;_startDeadline=null;
          state=NativeMusicState(phase:'error',error:'Audio service did not start. Retry.',tracks:state.tracks,index:state.index,source:state.source,autoplay:state.autoplay);
          notifyListeners();return;
        }
      }
      if(state.phase=='error'&&next.track==null)return;
      state=next;notifyListeners();
    }catch(_){}finally{_refreshing=false;}
  }
  Future<void> command(String action,{int value=0,int other=0})async{
    if(_closed)return;
    if(action=='stop'){
      ++_generation;_starting=false;_pendingId=null;_startDeadline=null;
      try{await _channel.invokeMethod<void>('command',{'action':'stop'});}catch(_){}
      state=const NativeMusicState();notifyListeners();return;
    }
    if(action=='retry'&&state.phase=='error'){
      if(state.tracks.isNotEmpty)await start(MusicQueue(state.tracks,state.index,source:state.source,autoplay:state.autoplay));
      return;
    }
    try{await _channel.invokeMethod<void>('command',{'action':action,'value':value,'other':other});await refresh();}
    catch(_){}
  }
  Future<bool> enqueueNext(MusicTrack track)async{
    if(_closed||!validMusicVideoId(track.id)||track.label.length>120||track.channel.length>120)return false;
    try{
      final added=await _channel.invokeMethod<bool>('enqueueNext',{'track':jsonEncode(track.saved)})??false;
      if(added)await refresh();
      return added;
    }catch(_){return false;}
  }
  void stopObserving(){_poll?.cancel();_poll=null;}
  @override void dispose(){_closed=true;_poll?.cancel();super.dispose();}
}

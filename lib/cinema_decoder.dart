import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mv;
import 'package:video_player/video_player.dart';

/// Preserve the existing cinema player's value contract and controls across
/// both native decoders. No decoder-specific UI is exposed by this adapter.
abstract class CinemaDecoder extends ValueNotifier<VideoPlayerValue>{
  CinemaDecoder():super(const VideoPlayerValue(duration:Duration.zero));
  String get dataSource;
  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);
  bool isAudioTrackSupportAvailable();
  Future<List<VideoAudioTrack>> getAudioTracks();
  Future<void> selectAudioTrack(String id);
  Widget surface();
  Future<void>? get firstFrame=>null;
  Future<void> release();
}

class CompatibilityDecoder extends CinemaDecoder{
  CompatibilityDecoder(this.controller){controller.addListener(_sync);}
  final VideoPlayerController controller;
  bool _released=false;
  void _sync(){if(!_released)value=controller.value;}
  @override String get dataSource=>controller.dataSource;
  @override Future<void> initialize()async{await controller.initialize();_sync();}
  @override Future<void> play()=>controller.play();
  @override Future<void> pause()=>controller.pause();
  @override Future<void> seekTo(Duration position)=>controller.seekTo(position);
  @override bool isAudioTrackSupportAvailable()=>controller.isAudioTrackSupportAvailable();
  @override Future<List<VideoAudioTrack>> getAudioTracks()=>controller.getAudioTracks();
  @override Future<void> selectAudioTrack(String id)=>controller.selectAudioTrack(id);
  @override Widget surface()=>VideoPlayer(controller);
  @override Future<void> release()async{
    if(_released)return;
    _released=true;controller.removeListener(_sync);
    try{await controller.dispose();}finally{super.dispose();}
  }
}

/// Experimental desktop-inspired decoder. Keep media_kit lazy so a device
/// with an incompatible native library can still open the app via ExoPlayer.
class NativeCinemaDecoder extends CinemaDecoder{
  NativeCinemaDecoder(this.uri,this.headers,{required this.tv,this.embeddedSubtitleLanguage}){
    mk.MediaKit.ensureInitialized();
    _player=mk.Player(configuration:mk.PlayerConfiguration(
      bufferSize:tv?16*1024*1024:32*1024*1024));
    try{
      _video=mv.VideoController(_player,configuration:const mv.VideoControllerConfiguration(
        enableHardwareAcceleration:true));
      _errors=_player.stream.error.listen((_) {
        if(!_released)value=value.copyWith(errorDescription:'Native Cinema decoder error');
      });
      // media_kit reports renderer initialization failures on its log stream.
      _videoLogs = _player.stream.log.listen((log) {
        if (!_released && (log.level == 'error' || log.level == 'fatal') &&
            log.prefix.startsWith('vo/')) {
          value = value.copyWith(errorDescription: 'Native Cinema video output error');
        }
      });
    }catch(_){unawaited(_player.dispose());rethrow;}
  }
  final Uri uri;
  final Map<String,String> headers;
  final bool tv;
  // Only local playback enables embedded subtitles; streaming retains its overlay.
  final String? embeddedSubtitleLanguage;
  List<mk.SubtitleTrack> get embeddedSubtitleTracks=>_player.state.tracks.subtitle;
  String get selectedEmbeddedSubtitle=>_player.state.track.subtitle.id;
  Future<void> selectEmbeddedSubtitle(String id)async{
    if(id=='no'){await _player.setSubtitleTrack(mk.SubtitleTrack.no());return;}
    if(id=='auto'){await _player.setSubtitleTrack(mk.SubtitleTrack.auto());return;}
    final track=embeddedSubtitleTracks.where((t)=>t.id==id).firstOrNull;
    if(track!=null)await _player.setSubtitleTrack(track);
  }
  late final mk.Player _player;
  late final mv.VideoController _video;
  StreamSubscription<String>? _errors;
  StreamSubscription<mk.PlayerLog>? _videoLogs;
  Timer? _sample;
  bool _released=false,_initialized=false;
  @override String get dataSource=>uri.toString();
  void _sync(){
    if(_released)return;
    final state=_player.state;
    final width=state.width??0,height=state.height??0;
    final duration=state.duration,position=state.position;
    final end=duration>Duration.zero&&state.buffer>duration?duration:state.buffer;
    value=value.copyWith(duration:duration,position:position,
      size:width>0&&height>0?Size(width.toDouble(),height.toDouble()):Size.zero,
      isInitialized:_initialized,isPlaying:state.playing,isBuffering:state.buffering,
      isCompleted:state.completed,
      buffered:end>position?[DurationRange(position,end)]:const []);
  }
  @override Future<void> initialize()async{
    await _player.open(mk.Media(uri.toString(),httpHeaders:headers),play:false);
    // Wait only for real metadata, not an arbitrary startup buffer target.
    final clock=Stopwatch()..start();
    while(!_released){
      if(value.hasError)throw StateError(value.errorDescription ?? 'Native Cinema decoder error');
      final state=_player.state;
      if(state.duration>Duration.zero&&(state.width??0)>0&&(state.height??0)>0)break;
      if(clock.elapsed>const Duration(seconds:30))throw TimeoutException('Native Cinema decoder initialization');
      await Future<void>.delayed(const Duration(milliseconds:60));
    }
    if(_released)throw StateError('Decoder released');
    // Streaming's external caption overlay stays its single renderer.
    final language=embeddedSubtitleLanguage;
    if(language==null||language=='off'){
      await _player.setSubtitleTrack(mk.SubtitleTrack.no());
    }else{
      final aliases=language=='fil'?const ['fil','tgl','tl']:const ['eng','en'];
      final match=embeddedSubtitleTracks.where((t)=>aliases.contains(t.language?.toLowerCase())).firstOrNull;
      await _player.setSubtitleTrack(match??mk.SubtitleTrack.auto());
    }
    if(_released)throw StateError('Decoder released');
    _initialized=true;_sync();
    _sample=Timer.periodic(const Duration(milliseconds:150),(_)=>_sync());
  }
  @override Future<void> play()=>_player.play();
  @override Future<void> pause()=>_player.pause();
  @override Future<void> seekTo(Duration position)=>_player.seek(position);
  @override bool isAudioTrackSupportAvailable()=>true;
  @override Future<List<VideoAudioTrack>> getAudioTracks()async{
    final state=_player.state;
    return [for(final track in state.tracks.audio)
      if(track.id!='auto'&&track.id!='no')VideoAudioTrack(
        id:track.id,label:track.title,language:track.language,codec:track.codec,
        channelCount:track.channelscount,isSelected:state.track.audio.id==track.id)];
  }
  @override Future<void> selectAudioTrack(String id)async{
    final track=_player.state.tracks.audio.where((track)=>track.id==id).firstOrNull;
    if(track==null)throw StateError('Audio track no longer available');
    await _player.setAudioTrack(track);
  }
  @override Future<void> get firstFrame=>_video.waitUntilFirstFrameRendered;
  @override Widget surface()=>mv.Video(controller:_video,controls:mv.NoVideoControls,
    wakelock:false,fit:BoxFit.contain);
  @override Future<void> release()async{
    if(_released)return;
    _released=true;_sample?.cancel();
    try{await _videoLogs?.cancel();await _errors?.cancel();await _player.dispose();}finally{super.dispose();}
  }
}

import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import 'music_playback_provider.dart';

Future<String> musicEmbedOrigin() async {
  const channel=MethodChannel('gg.isme/music_addon');
  final appId=await channel.invokeMethod<String>('appId');
  if(appId==null||!RegExp(r'^[A-Za-z0-9_.]+$').hasMatch(appId)){
    throw StateError('Application identity is unavailable');
  }
  return 'https://${appId.toLowerCase()}';
}

/// The official IFrame API is the only YouTube playback transport.
/// This WebView is not connected to the Brave filter or the add-on JS bridge.
class IframeMusicPlayer implements MusicPlayerPort {
  final String origin;
  final _events=StreamController<MusicPlaybackEvent>.broadcast();
  late final YoutubePlayerController controller;
  StreamSubscription<YoutubePlayerValue>? _values;
  StreamSubscription<YoutubeVideoState>? _positions;
  Future<void>? _init;
  bool _closed=false;
  MusicPhase _phase=MusicPhase.loading;
  Duration _position=Duration.zero,_duration=Duration.zero;

  IframeMusicPlayer(this.origin){
    controller=YoutubePlayerController(
      params:YoutubePlayerParams(origin:origin,showControls:true,playsInline:true,
        showFullscreenButton:false,videoStateUpdateInterval:500),
      onWebResourceError:(e){
        if(e.isForMainFrame==true)_send(MusicPhase.error,error:'YouTube could not load. Check your internet connection and retry.');
      },
    );
    _values=controller.stream.listen(_value);
    _positions=controller.videoStateStream.listen((state){
      _position=state.position;
      _send(_phase);
    });
  }

  @override Stream<MusicPlaybackEvent> get events=>_events.stream;
  void _send(MusicPhase phase,{String? error}){
    if(_closed)return;
    if(_phase==MusicPhase.error&&phase!=MusicPhase.error)return;
    _phase=phase;
    _events.add(MusicPlaybackEvent(phase,position:_position,duration:_duration,error:error));
  }

  void _value(YoutubePlayerValue value){
    if(_closed)return;
    if(value.hasError){
      _send(MusicPhase.error,error:youtubeMusicError(value.error));
      return;
    }
    if(value.metaData.duration>Duration.zero)_duration=value.metaData.duration;
    final phase=switch(value.playerState){
      PlayerState.unknown=>MusicPhase.loading,
      PlayerState.unStarted=>MusicPhase.ready,
      PlayerState.cued=>MusicPhase.ready,
      PlayerState.playing=>MusicPhase.playing,
      PlayerState.paused=>MusicPhase.paused,
      PlayerState.buffering=>MusicPhase.buffering,
      PlayerState.ended=>MusicPhase.ended,
    };
    _send(phase);
  }

  @override Future<void> prepare(String id,{bool autoplay=false}) async {
    if(_closed)return;
    // Initialize the documented controller with a visible WebView and cue the ID.
    // Do not load autoplaying audio or rewrite provider resources.
    // Give the route a frame to mount the visible native WebView before loading.
    await WidgetsBinding.instance.endOfFrame;
    if(_closed)return;
    _init=controller.initWithParams(params:controller.params,baseUrl:origin);
    await _init;
    if(_closed)return;
    if(autoplay){await controller.loadVideoById(videoId:id);}
    else{await controller.cueVideoById(videoId:id);}
    if(!_closed&&_phase==MusicPhase.loading)_send(MusicPhase.ready);
  }
  @override Future<void> play()=>_closed?Future.value():controller.playVideo();
  @override Future<void> pause()=>_closed?Future.value():controller.pauseVideo();
  @override Future<void> seek(Duration position)=>_closed?Future.value():controller.seekTo(seconds:position.inMilliseconds/1000,allowSeekAhead:true);
  @override Future<void> close() async {
    if(_closed)return;
    _closed=true;
    await _values?.cancel();await _positions?.cancel();
    // Wait for any already submitted HTML load before clearing the page.
    try{await _init?.timeout(const Duration(seconds:5));}catch(_){}
    try{await controller.webViewController.loadRequest(Uri.parse('about:blank')).timeout(const Duration(seconds:3));}catch(_){}
    // The native WebView is detached by the screen before another port is created.
    unawaited(controller.close().catchError((Object _){}));
    await _events.close();
  }
}

String youtubeMusicError(YoutubeError error)=>switch(error){
  YoutubeError.invalidParam=>'Invalid YouTube video ID. Select another track.',
  YoutubeError.videoNotFound||YoutubeError.cannotFindVideo=>'This video is unavailable or private. Choose another track.',
  YoutubeError.notEmbeddable||YoutubeError.sameAsNotEmbeddable||YoutubeError.sameAsNotEmbeddable2=>'The owner has disabled embedded playback. Choose another track.',
  YoutubeError.html5Error=>'The YouTube player could not play this video. Retry or choose another track.',
  _=>'YouTube playback is unavailable. Retry or choose another track.',
};

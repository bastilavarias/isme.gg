import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mv;
import 'package:video_player/video_player.dart';
import 'automatic_subtitles.dart';

/// Preserve the existing cinema player's value contract and controls across
/// both native decoders. No decoder-specific UI is exposed by this adapter.
abstract class CinemaDecoder extends ValueNotifier<VideoPlayerValue>{
  CinemaDecoder():super(const VideoPlayerValue(duration:Duration.zero));
  String get dataSource;
  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);
  Future<void> setRate(double rate);
  Future<void> setVolume(double volume);
  bool isAudioTrackSupportAvailable();
  Future<List<VideoAudioTrack>> getAudioTracks();
  Future<void> selectAudioTrack(String id);
  Widget surface({double? subtitleFontSize});
  List<mk.SubtitleTrack> get embeddedSubtitles => const [];
  mk.SubtitleTrack? get activeSubtitle => null;
  bool get nativeSubtitles => false;
  bool get supportsEmbeddedSubtitles => nativeSubtitles;
  String get embeddedCaptionText => '';
  Uint8List? get embeddedCaptionBitmap => null;
  Listenable get subtitleUpdates => this;
  Future<void> suspendEmbeddedSubtitles() async {}
  void startSubtitles(String language) {}
  Future<void> selectSubtitle(String id) async {}
  Future<void> attachSubtitle(String text, String label, String language) async {}
  Future<Map<String,dynamic>> diagnostics() async => {};
  Future<void>? get firstFrame=>null;
  Future<void> release();
}

class CompatibilityDecoder extends CinemaDecoder{
  CompatibilityDecoder(this.controller){
    controller.addListener(_sync);
    _subtitles=AutomaticSubtitles(changes:_trackChanges.stream,
      readTracks:()=>_tracks,selectTrack:(track)=>_selectTrack(track.id));
  }
  static const _bridge=MethodChannel('gg.isme/embedded_subtitles');
  final _trackChanges=StreamController<List<mk.SubtitleTrack>>.broadcast(sync:true);
  final _subtitleUpdates=ChangeNotifier();
  late final AutomaticSubtitles _subtitles;
  List<mk.SubtitleTrack> _tracks=[];
  mk.SubtitleTrack? _selected;
  String _caption='';
  Uint8List? _bitmap;
  Timer? _captionPoll;
  bool _sampling=false,_bridgeAvailable=true,_suppressCues=true,_seeking=false;
  int _captionRevision=0;
  bool get _canBridge=>!_released&&_bridgeAvailable&&controller.value.isInitialized;
  // Verified against the pinned video_player 2.11.1 controller. This is a
  // testing-visible ID, not a public stable integration API.
  Map<String,Object> get _bridgeArgs=>{
    // ignore: invalid_use_of_visible_for_testing_member
    'playerId':controller.playerId,
  };
  @override bool get supportsEmbeddedSubtitles=>_bridgeAvailable;
  @override List<mk.SubtitleTrack> get embeddedSubtitles=>_tracks;
  @override mk.SubtitleTrack? get activeSubtitle=>_suppressCues?null:_selected;
  @override String get embeddedCaptionText=>_suppressCues?'':_caption;
  @override Uint8List? get embeddedCaptionBitmap=>_suppressCues?null:_bitmap;
  @override Listenable get subtitleUpdates=>_subtitleUpdates;
  @override void startSubtitles(String language){
    if(!_canBridge)return;
    _subtitles.start(language:language);
    _captionPoll??=Timer.periodic(const Duration(milliseconds:350),(_)=>unawaited(_sampleCaptions()));
    unawaited(_sampleCaptions());
  }
  Future<void> _sampleCaptions()async{
    if(!_canBridge||_sampling||_seeking)return;
    _sampling=true;
    final revision=_captionRevision;
    try{
      final snapshot=await _bridge.invokeMapMethod<String,dynamic>('snapshot',_bridgeArgs);
      if(!_canBridge||snapshot==null||revision!=_captionRevision)return;
      final tracks=(snapshot['tracks'] as List? ?? []).whereType<Map>().map((t)=>
        mk.SubtitleTrack(t['id'].toString(),t['title'] as String?,t['language'] as String?)).toList();
      final changed=!listEquals(_tracks.map((t)=>'${t.id}|${t.title}|${t.language}').toList(),
        tracks.map((t)=>'${t.id}|${t.title}|${t.language}').toList());
      _tracks=tracks;
      final selected=tracks.where((t)=>t.id==snapshot['selected']).firstOrNull;
      final text=snapshot['text'] as String? ?? '';
      final bitmap=snapshot['bitmap'] as Uint8List?;
      final displayChanged=selected?.id!=_selected?.id||text!=_caption||!listEquals(bitmap,_bitmap);
      _selected=selected;_caption=text;_bitmap=bitmap;
      if(changed)_trackChanges.add(tracks);
      if(changed||displayChanged){_subtitleUpdates.notifyListeners();notifyListeners();}
    }catch(_){
      // Bridge failures must never break Compatibility playback or external CC.
      if(!_released){_bridgeAvailable=false;_captionPoll?.cancel();_captionPoll=null;
        _tracks=[];_selected=null;_caption='';_bitmap=null;_subtitleUpdates.notifyListeners();notifyListeners();}
    }finally{_sampling=false;}
  }
  Future<void> _selectTrack(String id)async{
    if(!_canBridge)throw StateError('Embedded subtitles unavailable');
    final revision=++_captionRevision;
    _suppressCues=true;_caption='';_bitmap=null;
    try{await _bridge.invokeMethod<void>('select',{..._bridgeArgs,'trackId':id});}
    catch(_){if(!_released&&revision==_captionRevision){_suppressCues=id=='no';_subtitleUpdates.notifyListeners();notifyListeners();}rethrow;}
    if(!_canBridge||revision!=_captionRevision)return;
    _suppressCues=id=='no';
    _selected=id=='no'?null:_tracks.where((t)=>t.id==id).firstOrNull;
    _subtitleUpdates.notifyListeners();notifyListeners();
    unawaited(_sampleCaptions());
  }
  @override Future<void> selectSubtitle(String id)async{
    if(!_canBridge){
      if(id=='no')return;
      throw StateError('Embedded subtitles unavailable');
    }
    if(id=='no'){await suspendEmbeddedSubtitles();return;}
    await _subtitles.select(id);
  }
  @override Future<void> suspendEmbeddedSubtitles()async{
    // Texture rendering has no native subtitle view. Suppression remains safe
    // even if a device's bridge cannot disable text tracks.
    _suppressCues=true;_caption='';_bitmap=null;
    if(_canBridge){try{await _subtitles.select('no');}catch(_){}}
    if(!_released){_subtitleUpdates.notifyListeners();notifyListeners();}
  }
  @override Future<Map<String,dynamic>> diagnostics()async{
    if(!_canBridge)return {};
    return await _bridge.invokeMapMethod<String,dynamic>('diagnostics',_bridgeArgs)??{};
  }
  final VideoPlayerController controller;
  bool _released=false;
  void _sync(){if(!_released)value=controller.value;}
  @override String get dataSource=>controller.dataSource;
  @override Future<void> initialize()async{await controller.initialize();_sync();}
  @override Future<void> play()=>controller.play();
  @override Future<void> pause()=>controller.pause();
  @override Future<void> seekTo(Duration position)async{
    _seeking=true;_captionRevision++;_caption='';_bitmap=null;
    if(!_released)notifyListeners();
    try{await controller.seekTo(position);}finally{_captionRevision++;_seeking=false;}
    unawaited(_sampleCaptions());
  }
  @override Future<void> setRate(double rate)=>controller.setPlaybackSpeed(rate);
  @override Future<void> setVolume(double volume)=>controller.setVolume(volume/100);
  @override bool isAudioTrackSupportAvailable()=>controller.isAudioTrackSupportAvailable();
  @override Future<List<VideoAudioTrack>> getAudioTracks()=>controller.getAudioTracks();
  @override Future<void> selectAudioTrack(String id)=>controller.selectAudioTrack(id);
  @override Widget surface({double? subtitleFontSize})=>VideoPlayer(controller);
  @override Future<void> release()async{
    if(_released)return;
    _released=true;_captionRevision++;_captionPoll?.cancel();controller.removeListener(_sync);
    try{await _subtitles.dispose().timeout(const Duration(seconds:3));}catch(_){}
    await _trackChanges.close();_subtitleUpdates.dispose();
    try{await controller.dispose();}finally{super.dispose();}
  }
}

/// Experimental desktop-inspired decoder. Keep media_kit lazy so a device
/// with an incompatible native library can still open the app via ExoPlayer.
class NativeCinemaDecoder extends CinemaDecoder{
  NativeCinemaDecoder(this.uri,this.headers,{required this.tv,int? cacheMiB}){
    mk.MediaKit.ensureInitialized();
    _player=mk.Player(configuration:mk.PlayerConfiguration(
      bufferSize:(cacheMiB??(tv?16:32))*1024*1024));
    try{
      _video=mv.VideoController(_player,configuration:const mv.VideoControllerConfiguration(
        enableHardwareAcceleration:true));
      _subtitles=AutomaticSubtitles.forPlayer(_player);
      _errors=_player.stream.error.listen((error) {
        if(_released)return;
        final message=error.toLowerCase();
        // Subtitle loading is optional; it must never restart video.
        if(message.contains('subtitle')||message.contains('sub-add'))return;
        final network=RegExp(r'timeout|timed out|connection|network|socket|read error').hasMatch(message);
        value=value.copyWith(errorDescription:network?'Native Cinema connection error':'Native Cinema decoder error');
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
  late final mk.Player _player;
  late final mv.VideoController _video;
  late final AutomaticSubtitles _subtitles;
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
    // Arm the shared subtitle coordinator only after playback adoption.
    await _player.setSubtitleTrack(mk.SubtitleTrack.no());
    if(_released)throw StateError('Decoder released');
    _initialized=true;_sync();
    _sample=Timer.periodic(const Duration(milliseconds:150),(_)=>_sync());
  }
  @override Future<void> play()=>_player.play();
  @override Future<void> pause()=>_player.pause();
  @override Future<void> seekTo(Duration position)=>_player.seek(position);
  @override Future<void> setRate(double rate)=>_player.setRate(rate);
  @override Future<void> setVolume(double volume)=>_player.setVolume(volume);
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
  @override bool get nativeSubtitles=>true;
  @override List<mk.SubtitleTrack> get embeddedSubtitles=>_released?const []:_player.state.tracks.subtitle.where((t)=>t.id!='auto'&&t.id!='no'&&t.id.isNotEmpty).toList();
  @override mk.SubtitleTrack? get activeSubtitle=>_released?null:_player.state.track.subtitle;
  @override void startSubtitles(String language)=>_subtitles.start(language:language);
  @override Future<void> selectSubtitle(String id)async{
    if(_released)throw StateError('Decoder released');
    if(id!='no'&&id!='auto'&&!embeddedSubtitles.any((t)=>t.id==id))throw StateError('Subtitle track no longer available');
    await _subtitles.select(id);
  }
  @override Future<void> attachSubtitle(String text,String label,String language)=>_subtitles.selectExternal(mk.SubtitleTrack.data(text,title:label,language:language));
  @override Widget surface({double? subtitleFontSize})=>mv.Video(controller:_video,controls:mv.NoVideoControls,
    wakelock:false,fit:BoxFit.contain,subtitleViewConfiguration:mv.SubtitleViewConfiguration(
      style:TextStyle(fontSize:subtitleFontSize??17,height:1.25,color:Colors.white,backgroundColor:const Color(0xCC000000))));
  @override Future<Map<String,dynamic>> diagnostics()async{
    final native=_player.platform;
    if(_released||native is! mk.NativePlayer)return {};
    final result=<String,dynamic>{};
    for(final entry in {'droppedFrames':'frame-drop-count','decoderDroppedFrames':'decoder-frame-drop-count'}.entries){
      try{final value=int.tryParse(await native.getProperty(entry.value));if(value!=null&&value>=0)result[entry.key]=value;}catch(_){}
    }
    return result;
  }
  @override Future<void> release()async{
    if(_released)return;
    _released=true;_sample?.cancel();
    try{await _videoLogs?.cancel();await _errors?.cancel();await _subtitles.dispose().timeout(const Duration(seconds:3));}finally{try{await _player.dispose();}finally{super.dispose();}}
  }
}

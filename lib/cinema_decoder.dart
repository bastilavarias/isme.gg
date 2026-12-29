import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:video_player/video_player.dart';
import 'automatic_subtitles.dart';
import 'subtitle_policy.dart';

/// Android playback adapter. ExoPlayer is the only active decoder; Windows
/// retains its own libmpv adapter and shares subtitle policy.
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
  bool get supportsEmbeddedSubtitles => false;
  String get embeddedCaptionText => '';
  Uint8List? get embeddedCaptionBitmap => null;
  Listenable get subtitleUpdates => this;
  Future<void> suspendEmbeddedSubtitles() async {}
  void startSubtitles(String language) {}
  Future<void> waitForEmbeddedSubtitles({required String language, Duration timeout = const Duration(milliseconds: 1500)}) async {}
  Future<void> selectSubtitle(String id) async {}
  Future<Map<String,dynamic>> diagnostics() async => {};
  bool get renderedFrameObserved=>false;
  Future<void> release();
}

class ExoPlayerDecoder extends CinemaDecoder{
  ExoPlayerDecoder(this.controller){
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
  Completer<void>? _initialSnapshot;
  bool _sampling=false,_bridgeAvailable=true,_suppressCues=true,_seeking=false,_renderedFrame=false,_snapshotSeen=false;
  @override bool get renderedFrameObserved=>_renderedFrame;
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
    _captionPoll??=Timer.periodic(const Duration(milliseconds:100),(_)=>unawaited(_sampleCaptions()));
    unawaited(_sampleCaptions());
  }
  @override Future<void> waitForEmbeddedSubtitles({
    required String language,
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    if (!_canBridge) return;
    final deadline = DateTime.now().add(timeout);
    if (!_snapshotSeen) {
      final waiter = _initialSnapshot ??= Completer<void>();
      unawaited(_sampleCaptions());
      final remaining = deadline.difference(DateTime.now());
      if (remaining > Duration.zero) {
        await waiter.future.timeout(remaining, onTimeout: () {});
      }
    }
    if (!_canBridge) return;
    // After a resume seek, ExoPlayer may publish embedded text tracks a few
    // hundred milliseconds after the initial snapshot. Give it a short window
    // before falling back to external subtitles.
    final trackGrace = DateTime.now().add(const Duration(milliseconds: 450));
    while (_canBridge && _tracks.isEmpty && DateTime.now().isBefore(trackGrace) && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 75));
      if (_canBridge && _tracks.isEmpty) await _sampleCaptions();
    }
    if (!_canBridge || !SubtitlePolicy.preferredEmbedded(_tracks, language)) return;
    // A preferred embedded track exists; let AutomaticSubtitles finish its
    // debounce and native track selection so external subtitles don't preempt it.
    while (_canBridge && DateTime.now().isBefore(deadline)) {
      final current = activeSubtitle;
      if (current != null && SubtitlePolicy.preferredEmbedded([current], language)) return;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }
  void _markSnapshotSeen() {
    _snapshotSeen = true;
    final waiter = _initialSnapshot;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }
  Future<void> _sampleCaptions()async{
    if(!_canBridge||_sampling||_seeking)return;
    _sampling=true;
    final revision=_captionRevision;
    try{
      final snapshot=await _bridge.invokeMapMethod<String,dynamic>('snapshot',_bridgeArgs);
      if(!_canBridge||snapshot==null||revision!=_captionRevision)return;
      if((snapshot['renderedFrames'] as num? ?? 0)>0)_renderedFrame=true;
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
      _markSnapshotSeen();
    }catch(_){
      // Bridge failures must never break ExoPlayer playback or external CC.
      if(!_released){_bridgeAvailable=false;_captionPoll?.cancel();_captionPoll=null;
        _tracks=[];_selected=null;_caption='';_bitmap=null;_subtitleUpdates.notifyListeners();notifyListeners();}
      _markSnapshotSeen();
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
    _markSnapshotSeen();
    try{await _subtitles.dispose().timeout(const Duration(seconds:3));}catch(_){}
    await _trackChanges.close();_subtitleUpdates.dispose();
    try{await controller.dispose();}finally{super.dispose();}
  }
}

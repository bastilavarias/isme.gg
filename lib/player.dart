import 'dart:async';
import 'package:flutter/foundation.dart';
import 'playback_recovery.dart';
import 'playback_core.dart';
import 'source_reports.dart';
import 'subtitle_policy.dart';
import 'playback_device_profile.dart';
import 'media_identity.dart';
import 'runtime_lookup.dart';
import 'cinema_decoder.dart';
import 'decoder_policy.dart';
import 'playback_screen_guard.dart';
import 'playback_mascot.dart';
import 'minimal_playback_loading.dart';
import 'adaptive_buffering.dart';
import 'player_preferences.dart';
import 'subtitle_session.dart';
import 'subtitle_text.dart';
import 'playback_selection.dart';
import 'player_quality.dart';
import 'player_buffering.dart';
import 'mobile_playback_lifecycle.dart';
import 'app_preferences.dart';
import 'next_episode.dart';
import 'back_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'design.dart';
import 'engine.dart';

const _performanceDiagnostics=kDebugMode||bool.fromEnvironment('ISME_PERFORMANCE_PREVIEW');

class CinemaPlayer extends StatefulWidget {
  final Movie movie;
  final NativeEngine engine;
  final History history;
  final String magnet;
  const CinemaPlayer({super.key, required this.movie, required this.engine, required this.history, this.magnet = ''});
  @override State<CinemaPlayer> createState() => _CinemaPlayerState();
}
class _CinemaPlayerState extends State<CinemaPlayer> with WidgetsBindingObserver {
  CinemaDecoder? player;
  bool _touchLocked=false,_mobileFullscreen=false,_inPip=false,_mediaLease=false;
  static const _mediaChannel=MethodChannel('gg.isme/background_playback');
  Future<bool> _mediaCall(String method,[Map<String,dynamic>? args])async{
    if(widget.engine.tv)return false;
    try{return await _mediaChannel.invokeMethod<bool>(method,args)??false;}catch(_){return false;}
  }
  Future<void> _startMediaLease()async{
    if(widget.engine.tv)return;
    _mediaChannel.setMethodCallHandler((call)async{
      if(closed||!mounted)return;
      if(call.method=='pip'){
        setState(()=>_inPip=call.arguments==true);
        if(!_inPip)showControls();
      }else if(call.method=='command'){
        final action=call.arguments;
        if(action=='stop'){await leave();return;}
        if(action=='pause'){
          if(busy||player==null){setState(()=>wantsPlayback=false);await _mediaCall('abandonFocus');}
          else await setPlaying(false);
        }
        if(action=='play'&&!busy&&player!=null)await setPlaying(true);
        if(action is String&&action.startsWith('seek:')&&!busy&&player!=null){
          final ms=int.tryParse(action.substring(5));
          final c=player!;
          if(ms!=null){final target=Duration(milliseconds:ms.clamp(0,c.value.duration.inMilliseconds).toInt());
            setState(()=>_markSeek(target,c.value.duration));await c.seekTo(target);}
        }
      }
    });
    _mediaLease=await _mediaCall('start',{'pip':AppPreferences.pictureInPicture(widget.history.prefs)});
    if(closed){await _mediaCall('stop');return;}
    if(!_mediaLease&&mounted)notice('Background playback service unavailable.');
  }
  Future<bool> _requestMediaFocus()async{
    if(widget.engine.tv||!_mediaLease)return true;
    for(var i=0;i<5&&!closed;i++){
      if(await _mediaCall('focus'))return true;
      await Future<void>.delayed(const Duration(milliseconds:150));
    }
    return false;
  }
  Future<void> _updateMediaSession([CinemaDecoder? c])async{
    if(!_mediaLease||closed)return;
    final v=c?.value;
    await _mediaCall('update',{'title':_movie.title,
      'playing':wantsPlayback&&v!=null&&!v.hasError&&!v.isCompleted,
      'position':v?.position.inMilliseconds??0,'duration':v?.duration.inMilliseconds??0,'rate':playbackRate});
  }
  double? _doubleTapX;
  Duration? _scrubTarget;
  Future<void> _toggleFullscreen() => _setMobileFullscreen(!_mobileFullscreen);
  Future<void> _setMobileFullscreen(bool enable) async{
    if(widget.engine.tv||closed||!mounted||enable==_mobileFullscreen)return;
    setState(()=>_mobileFullscreen=enable);
    try{
      await SystemChrome.setPreferredOrientations(enable?
        [DeviceOrientation.landscapeLeft,DeviceOrientation.landscapeRight]:[]);
      await SystemChrome.setEnabledSystemUIMode(enable?SystemUiMode.immersiveSticky:SystemUiMode.edgeToEdge);
    }catch(_){if(mounted&&!closed)notice('Fullscreen is unavailable on this device.');}
    if(mounted&&!closed)showControls();
  }
  Future<void> _restoreMobileDisplay() async{
    if(widget.engine.tv||!_mobileFullscreen)return;
    _mobileFullscreen=false;
    try{
      await SystemChrome.setPreferredOrientations([]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }catch(_){}
  }
  void _toggleLock(){
    if(widget.engine.tv||closed)return;
    hide?.cancel();
    setState((){_touchLocked=!_touchLocked;controls=!_touchLocked;});
    if(!_touchLocked)showControls();
  }
  void _touchTap(){
    if(_touchLocked||closed||leaving)return;
    if(controls)hideControls();
    else showControls();
  }
  late Movie _movie;
  String? _runtimeLookupId;
  Duration? _expectedMovieRuntime;
  final _nextGate=NextEpisodeGate();
  final _watchClock=Stopwatch()..start();
  final _nextFocus=FocusNode(debugLabel:'Play next episode'),_creditsFocus=FocusNode(debugLabel:'Watch credits'),
    _skipIntroFocus=FocusNode(debugLabel:'Skip intro');
  Movie? _next;
  Timer? _countdownTimer;
  int? _countdown;
  bool _nextKnown=false,_nextChecking=false,_nextDismissed=false,_nearEnd=false,
    _prepareRequested=false,_transitioning=false,_foreground=true,_introSkipped=false;
  int _nextFailures=0;
  DateTime? _lastNextFailure;
  Future<void> _prepOps=Future.value();
  bool get _episodic=>_movie.isEpisode&&widget.magnet.isEmpty;
  bool get _autoplay=>AppPreferences.autoplay(widget.history.prefs);
  bool get _showNext=>_next!=null&&_nearEnd&&!_nextDismissed&&!_transitioning&&!busy&&!leaving;
  void _queuePreparation(Movie current,Movie next,int n){
    if(_prepareRequested||widget.engine.memoryPressure||deviceProfile.preferCompatibility)return;
    _prepareRequested=true;
    _prepOps=_prepOps.then((_)async{
      if(!active(n)||!_prepareRequested||_movie.id!=current.id)return;
      try{await widget.engine.prepareNext(current,next);}catch(_){}
    });
  }
  void _cancelPreparation(){
    if(!_prepareRequested)return;
    _prepareRequested=false;
    final current=_movie;
    _prepOps=_prepOps.then((_)async{try{await widget.engine.cancelNext(current);}catch(_){}});
  }
  void _stopCountdown(){
    _countdownTimer?.cancel();_countdownTimer=null;_countdown=null;
  }
  void _resetNext(){
    _stopCountdown();_nextGate.reset();
    _next=null;_nextKnown=false;_nextChecking=false;_nextDismissed=false;_nearEnd=false;
    _prepareRequested=false;_nextFailures=0;_lastNextFailure=null;_introSkipped=false;
  }
  Future<void> _skipIntro(CinemaDecoder c)async{
    if(_introSkipped||leaving)return;
    final target=SkipIntroPolicy.targetPosition(c.value.position,c.value.duration);
    setState(()=>_introSkipped=true);
    try{
      await c.seekTo(target);
      if(mounted)notice('Skipped intro (+85s)');
    }catch(_){}
  }
  Future<void> _lookupNext(int n) async{
    if(_nextKnown||_nextChecking||_nextFailures>=2)return;
    if(_lastNextFailure!=null&&DateTime.now().difference(_lastNextFailure!)<const Duration(seconds:5))return;
    _nextChecking=true;
    final current=_movie;
    try{
      final result=await findNextEpisode(widget.engine,current);
      if(!active(n)||_movie.id!=current.id)return;
      setState((){_next=result;_nextKnown=true;});
      final c=player;
      if(c!=null&&c.value.isCompleted)_maybeCountdown();
    }catch(_){
      if(active(n)){_nextFailures++;_lastNextFailure=DateTime.now();}
    }finally{if(active(n))_nextChecking=false;}
  }
  void _sampleNext(CinemaDecoder c,int n){
    if(!_episodic||!_foreground||_transitioning)return;
    final v=c.value;
    final stable=_nextGate.sample(position:v.position,duration:v.duration,now:_watchClock.elapsed,
      playing:v.isPlaying,buffering:v.isBuffering);
    final near=v.isCompleted||NextEpisodeGate.preview(v.position,v.duration);
    if(near!=_nearEnd){
      if(!near)_stopCountdown();
      setState(()=>_nearEnd=near);
    }
    if(v.isCompleted){
      if(!_nextDismissed&&!_nextKnown)unawaited(_lookupNext(n));
      _maybeCountdown();return;
    }
    if(v.isBuffering||!v.isPlaying||v.duration<=Duration.zero||
        v.position.inMilliseconds/v.duration.inMilliseconds<.60){
      _cancelPreparation();
    }
    if(v.duration>Duration.zero&&v.position.inMilliseconds/v.duration.inMilliseconds<.60&&_nextDismissed){
      setState(()=>_nextDismissed=false);
    }
    if(_nextDismissed)return;
    if((stable&&_autoplay)||near||(_autoplay&&NextEpisodeGate.withinPrebufferWindow(v.position,v.duration)&&!v.isBuffering&&v.isPlaying)){
      if(!_nextKnown)unawaited(_lookupNext(n));
      if((stable||NextEpisodeGate.withinPrebufferWindow(v.position,v.duration))&&_autoplay&&_next!=null&&!v.isBuffering)_queuePreparation(_movie,_next!,n);
    }
  }
  void _maybeCountdown(){
    if(!_showNext||!_autoplay||_countdownTimer!=null||!_foreground||
        !currentRoute||settingsOpen||player?.value.isCompleted!=true)return;
    hide?.cancel();
    setState((){_countdown=5;controls=true;if(!widget.engine.tv)_touchLocked=false;});
    if(widget.engine.tv)WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&_showNext&&_countdown!=null)focusControl(_nextFocus);
    });
    _countdownTimer=Timer.periodic(const Duration(seconds:1),(_){
      if(!mounted||closed||!_foreground||!currentRoute||settingsOpen||
          !_showNext||player?.value.isCompleted!=true){
        _stopCountdown();if(mounted&&!closed)setState((){});return;
      }
      if((_countdown??0)<=1){_stopCountdown();unawaited(_playNext());}
      else{setState(()=>_countdown=_countdown!-1);}
    });
  }
  void _watchCredits(){
    _stopCountdown();_cancelPreparation();
    setState(()=>_nextDismissed=true);
    if(widget.engine.tv){showControls(focus:true);focusControl(playFocus);}
  }
  void _markSeek(Duration target,Duration duration){
    _nextGate.reset();_stopCountdown();
    continuity.reset();lastAdvance=DateTime.now();
    if(duration>Duration.zero&&target.inMilliseconds/duration.inMilliseconds<.60){
      _nextDismissed=false;_cancelPreparation();
    }
    _nearEnd=NextEpisodeGate.preview(target,duration);
  }
  Future<void> _playNext() async{
    final next=_next;
    if(next==null||_transitioning||closed||leaving||!currentRoute||!_foreground)return;
    _transitioning=true;_stopCountdown();
    final c=player;
    final n=++generation;
    cancelAttempt();watchdog?.cancel();saveTimer?.cancel();hide?.cancel();
    setState((){player=null;activePlaybackSource=null;busy=true;phase='Opening next episode';controls=true;progress=0;});
    if(c!=null){
      await save(c);
      try{await disposePlayback(c);}catch(_){}
    }
    if(!active(n)||leaving)return;
    // Same player route and engine: dispose the old decoder before starting
    // the next episode. Native preparation is consumed by its exact ID.
    setState((){
      _movie=next;resume=widget.history.position(next);lastPosition=resume;
      lastAdvance=DateTime.now();sources=[];requestedQuality=null;localSubtitleText=null;subtitleSession.reset();lastControl=null;lastBottom=null;
      _restoreSavedSubtitleChoice();
      _resetNext();_transitioning=false;wantsPlayback=true;
    });
    await start();
  }
  bool closed=false, busy=true, controls=true, leaving=false, wantsPlayback=true;
  int generation=0, progress=0, source=0;
  String? error;
  String phase='Starting', lastFault='none';
  bool diagnostics=false;
  String? lastFailureDetail;
  final retryFocus=FocusNode(debugLabel:'Retry playback'),otherSourceFocus=FocusNode(debugLabel:'Other source');
  Map<String,dynamic> audio={}, nativeState={};
  late final PlaybackCore playbackCore=PlaybackCore(health:widget.engine.sourceHealth);
  RecoveryBudget get recovery=>playbackCore.recovery;
  bool explicitSource=false,qualitySwitching=false;
  String? requestedQuality;
  double playbackRate=1,playbackVolume=100;
  bool fillPicture=false;
  bool get manualSelection=>explicitSource||widget.magnet.isNotEmpty;
  final Stopwatch startupClock=Stopwatch(), overallStartupClock=Stopwatch();
  int? overallFirstFrameMs;
  int? nativeReadyMs, probeMs, initializedMs, playRequestedMs, firstAdvanceMs, firstFrameMs;
  Duration playerStartupPosition=Duration.zero;
  bool waitingForPlayerFrame=false,playerClockStalled=false;
  bool checkingEngineHealth=false;
  String transport='http';
  bool fastStartup=false, adaptiveBuffering=false, bufferUrgent=false;
  int startupBufferTargetMs=0,startupBufferHoldMs=0,rebufferCount=0;
  DateTime? rebufferSince;
  final continuity=PlaybackContinuity();
  bool sourceHealthRecorded=false;
  int? bufferAheadMs(VideoPlayerValue v)=>AdaptiveBufferPolicy.aheadMs(
    positionMs:v.position.inMilliseconds,
    ranges:v.buffered.map((r)=>(startMs:r.start.inMilliseconds,endMs:r.end.inMilliseconds)));
  Future<void> finishPriority(CinemaDecoder c) async{
    try{await widget.engine.finishDirectStartup(c.dataSource).timeout(const Duration(seconds:1));}catch(_){}
  }
  Future<void> sendBufferUrgency(CinemaDecoder c,bool urgent) async{
    try{await widget.engine.updateDirectBuffer(c.dataSource,urgent).timeout(const Duration(seconds:1));}catch(_){}
  }
  void sampleAdaptiveBuffer(CinemaDecoder c,{required bool clockStalled}){
    if(!kDebugMode&&!adaptiveBuffering)return;
    final v=c.value,ahead=bufferAheadMs(c.value);
    if(adaptiveBuffering){
      final next=AdaptiveBufferPolicy.urgent(previous:bufferUrgent,
        wantsPlayback:wantsPlayback&&(!widget.engine.tv||_foreground)&&!v.isCompleted,buffering:v.isBuffering,aheadMs:ahead,clockStalled:clockStalled);
      if(next||bufferUrgent!=next)unawaited(sendBufferUrgency(c,next));
      if(kDebugMode&&next!=bufferUrgent)debugPrint('IsmePlayback: buffer-urgency=$next aheadMs=$ahead buffering=${v.isBuffering}');
      bufferUrgent=next;
    }
    if(!kDebugMode)return;
    final stalled=firstAdvanceMs!=null&&wantsPlayback&&(!widget.engine.tv||_foreground)&&!v.isCompleted&&(v.isBuffering||clockStalled);
    if(stalled&&rebufferSince==null){
      rebufferSince=DateTime.now();rebufferCount++;
      debugPrint('IsmePlayback: transport=$transport adaptiveBuffering=$adaptiveBuffering rebuffer-start count=$rebufferCount aheadMs=$ahead');
    }else if(!stalled&&rebufferSince!=null){
      debugPrint('IsmePlayback: transport=$transport adaptiveBuffering=$adaptiveBuffering rebuffer-end count=$rebufferCount sampledMs=${DateTime.now().difference(rebufferSince!).inMilliseconds}');
      rebufferSince=null;
    }
  }
  Future<void> prepareAdaptiveBuffer(CinemaDecoder c,int n,Completer<void> cancel,DateTime overall,bool resuming) async{
    // A bounded, best-effort native status sample; never wait on network telemetry.
    Map<String,dynamic> metrics={};
    try{metrics=await cancellable(widget.engine.status().timeout(const Duration(milliseconds:600)),cancel);}catch(_){}
    if(!active(n)||cancel.isCompleted||!wantsPlayback||(!_foreground&&widget.engine.tv))return;
    if(metrics['status']=='error')throw StateError(metrics['error']?.toString()??'Could not open media');
    final wait=(metrics['directReadMaxWaitMs'] as num?)?.toInt()??0;
    startupBufferTargetMs=AdaptiveBufferPolicy.startupTargetMs(readWaitMs:wait,
      initMs:(initializedMs??0)-(nativeReadyMs??0),resuming:resuming);
    final hold=Stopwatch()..start();
    var announced=false;
    while(active(n)&&!cancel.isCompleted&&wantsPlayback&&(!widget.engine.tv||_foreground)&&DateTime.now().isBefore(overall)){
      final v=c.value;
      if(v.hasError)throw StateError(v.errorDescription??'Playback error');
      final ahead=bufferAheadMs(v);
      if(!AdaptiveBufferPolicy.shouldHold(elapsedMs:hold.elapsedMilliseconds,aheadMs:ahead,
        targetMs:startupBufferTargetMs,remainingMs:(v.duration-v.position).inMilliseconds,buffering:v.isBuffering))break;
      if(!announced){
        announced=true;
        setState(()=>phase='Buffering startup');
      }
      await cancellable(Future<void>.delayed(const Duration(milliseconds:200)),cancel);
    }
    startupBufferHoldMs=hold.elapsedMilliseconds;
    if(kDebugMode)debugPrint('IsmePlayback: adaptive-startup targetMs=$startupBufferTargetMs heldMs=$startupBufferHoldMs aheadMs=${bufferAheadMs(c.value)} readWaitMs=$wait resuming=$resuming');
  }
  Future<void> disposePlayback(CinemaDecoder c) async {
    if(c.dataSource.startsWith('content://')){
      try{await widget.engine.cancelDirectReads(c.dataSource);}catch(_){}
    }
    await c.release();
  }
  String? storageFailureMessage(Object failure){
    final detail=failure.toString().toLowerCase();
    if(!detail.contains('not enough free device storage')&&!detail.contains('no space left'))return null;
    final disk=nativeState['storage'];
    if(disk is Map&&disk['selectedBytes'] is num&&disk['availableBytes'] is num&&disk['selectedBytes']>0){
      final remaining=(disk['selectedBytes']-(disk['allocatedBytes'] as num? ?? 0)).clamp(0,double.infinity);
      String size(num bytes)=>'${(bytes/1073741824).toStringAsFixed(2)} GiB';
      return 'Not enough playback storage. Need ${size(remaining)} more; ${size(disk['availableBytes'])} available after safety reserve. Try a smaller source.';
    }
    return 'Not enough free device storage. Try a smaller source or free some space.';
  }
  Duration resume=Duration.zero, lastPosition=Duration.zero;
  DateTime get lastAdvance=>playbackCore.progress.lastAdvance;
  set lastAdvance(DateTime value)=>playbackCore.progress.lastAdvance=value;
  List<Map<String,dynamic>> sources=[];
  Timer? hide, saveTimer, watchdog;
  Future<void>? pending;
  Completer<void>? cancellation;
  final subtitleSession=SubtitleSession();
  int? get captionId=>subtitleSession.selectedId;
  ActivePlaybackSource? activePlaybackSource;
  String get activeSubtitleLabel {
    if(captionId!=null)return subtitleSession.selectedLabel??'Subtitle';
    final track=player?.activeSubtitle;
    if(track==null||track.id=='no'||track.id=='auto')return 'Off';
    final label=[track.title,track.language].whereType<String>().where((s)=>s.isNotEmpty).join(' · ');
    return label.isEmpty?'Embedded subtitle':label;
  }
  Map<String,dynamic>? manualSubtitleChoice;
  String? localSubtitleText;
  bool settingsOpen=false;
  String? audioChoice, recommendedAudioId;
  int audioRevision=0;
  List<VideoAudioTrack> audioTracks=[];
  final FocusNode playerFocus=FocusNode(debugLabel:'Cinema player');
  final FocusNode playFocus=FocusNode(debugLabel:'Play or pause');
  final FocusNode backFocus=FocusNode(debugLabel:'Back'), debugFocus=FocusNode(debugLabel:'Diagnostics'),
    seekFocus=FocusNode(debugLabel:'Progress bar'), rewindFocus=FocusNode(debugLabel:'Rewind'),
    forwardFocus=FocusNode(debugLabel:'Forward'), ccFocus=FocusNode(debugLabel:'Subtitles'),
    audioFocus=FocusNode(debugLabel:'Audio'), switchSourceFocus=FocusNode(debugLabel:'Switch source'),
    sourceFocus=FocusNode(debugLabel:'Source');
  FocusNode? lastControl, lastBottom;
  List<FocusNode> get bottomNodes=>[rewindFocus,playFocus,forwardFocus,ccFocus,audioFocus,if(sources.length>1)switchSourceFocus,sourceFocus,if(_showNext)...[_nextFocus,_creditsFocus]];
  List<FocusNode> get topNodes=>[backFocus,if(kDebugMode)debugFocus];
  int get subtitleSize=>AppPreferences.size(widget.history.prefs);
  static const subtitleSizes=AppPreferences.sizes;
  double get captionFontSize=>captionFontSizeFor(subtitleSize,tv:widget.engine.tv);
  Duration get motion=>MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:220);
  String get loadingCaption {
    if(leaving)return 'Closing playback…';
    if(phase=='Recovering playback')return 'Retrying playback…';
    if(phase=='Validating stream')return 'Checking playback…';
    if(phase=='Initializing player')return 'Starting playback…';
    if(phase=='Buffering startup')return 'Buffering playback…';
    if(phase=='Stopping')return 'Closing playback…';
    switch(nativeState['status']){
      case 'resolving':return _movie.isEpisode?'Finding your episode…':'Finding your movie…';
      case 'loading':return 'Establishing a connection…';
      case 'buffering':return _movie.isEpisode?'Getting your episode ready…':'Getting your movie ready…';
      default:return recovery.total>1?'Retrying playback…':_movie.isEpisode?'Finding your episode…':'Finding your movie…';
    }
  }
  void focusControl(FocusNode node){
    if(node.context!=null&&node.canRequestFocus)node.requestFocus();
  }
  bool moveControl(LogicalKeyboardKey key){
    final left=key==LogicalKeyboardKey.arrowLeft,right=key==LogicalKeyboardKey.arrowRight,
      up=key==LogicalKeyboardKey.arrowUp,down=key==LogicalKeyboardKey.arrowDown;
    if(!left&&!right&&!up&&!down)return false;
    final top=topNodes,bottom=bottomNodes;
    final t=top.indexWhere((n)=>n.hasFocus),b=bottom.indexWhere((n)=>n.hasFocus);
    // No decoder or seek bar exists on the loading/error screen.
    if(player==null||error!=null||busy){
      if(t>=0){
        if(left||right)focusControl(top[(t+(right?1:-1)).clamp(0,top.length-1).toInt()]);
        else if(down&&error!=null)focusControl(retryFocus);
      }else if(error!=null){
        if(up)focusControl(otherSourceFocus.hasFocus?retryFocus:backFocus);
        else if(down&&sources.length>1)focusControl(otherSourceFocus);
        else if(!retryFocus.hasFocus&&!otherSourceFocus.hasFocus)focusControl(retryFocus);
      }else{focusControl(backFocus);}
      return true;
    }
    if(_showNext&&(_nextFocus.hasFocus||_creditsFocus.hasFocus)){
      if(left||right)focusControl(right?_creditsFocus:_nextFocus);
      else if(up)focusControl(backFocus);
      else if(down)focusControl(playFocus);
    }else if(seekFocus.hasFocus){
      if(left||right){unawaited(seek(right?10:-10));}
      else if(up){focusControl(_showNext?_nextFocus:backFocus);}
      else{focusControl(bottom.contains(lastBottom)?lastBottom!:playFocus);}
    }else if(t>=0){
      if(left||right){focusControl(top[(t+(right?1:-1)).clamp(0,top.length-1).toInt()]);}
      else if(down&&player!=null){focusControl(seekFocus);}
    }else if(b>=0){
      if(left||right){focusControl(bottom[(b+(right?1:-1)).clamp(0,bottom.length-1).toInt()]);}
      else if(up){focusControl(seekFocus);}
    }else{
      if(player==null)return false;
      focusControl(playFocus);
    }
    return true;
  }
  String get subtitleLanguage=>AppPreferences.subtitles(widget.history.prefs);
  void _restoreSavedSubtitleChoice() {
    if (widget.magnet.isNotEmpty) {
      manualSubtitleChoice = null;
      return;
    }
    final saved = SubtitleChoiceStore.load(widget.history.prefs, _movie.id);
    manualSubtitleChoice = saved;
    final offsetMs = SubtitleChoiceStore.offsetMsOf(saved);
    if (offsetMs != 0) subtitleSession.setOffset(Duration(milliseconds: offsetMs));
  }
  @override void initState(){
    super.initState();WidgetsBinding.instance.addObserver(this);
    unawaited(widget.engine.setPlaybackActive(true));
    _movie=widget.movie;
    _restoreSavedSubtitleChoice();
    resume=widget.magnet.isEmpty?widget.history.position(_movie):Duration.zero;
    HardwareKeyboard.instance.addHandler(fallbackRemote);
    if(!widget.engine.tv)unawaited(_setMobileFullscreen(true));
    unawaited(()async{
      await _startMediaLease();
      if(!closed&&mounted)await start();
    }());
  }
  bool active(int n)=>mounted&&!closed&&n==generation;
  void cancelAttempt(){
    final c=cancellation;
    if(c!=null&&!c.isCompleted)c.complete();
  }
  Future<T> cancellable<T>(Future<T> task, Completer<void> cancel) => Future.any<T>([
    task, cancel.future.then<T>((_)=>throw const PlaybackFailure(PlaybackFault.internal,'Playback cancelled'))
  ]);
  void rememberPosition(CinemaDecoder c){
    final v=c.value;
    if(v.isInitialized&&!v.hasError)resume=v.position;
    else if(lastPosition>Duration.zero)resume=lastPosition;
  }
  PlaybackDeviceProfile deviceProfile=const PlaybackDeviceProfile(32,false,'Mobile');
  Map<String,dynamic> memoryMetrics={},decoderMetrics={};
  bool samplingMemory=false;
  DateTime? lastMemorySample;
  Future<void> sampleDeviceMemory(CinemaDecoder c,int n) async {
    if(samplingMemory||(lastMemorySample!=null&&DateTime.now().difference(lastMemorySample!)<const Duration(seconds:15)))return;
    samplingMemory=true;lastMemorySample=DateTime.now();
    try{
      final data=await widget.engine.memoryDiagnostics().timeout(const Duration(seconds:2));
      if(!samePlayer(c,n))return;
      memoryMetrics=data;widget.engine.memoryPressure=data['lowMemory']==true;
      if(widget.engine.memoryPressure)_cancelPreparation();
      if(diagnostics){
        final metrics=await c.diagnostics().timeout(const Duration(seconds:2));
        if(samePlayer(c,n))setState(()=>decoderMetrics=metrics);
      }
    }catch(_){/* Diagnostic failure never interrupts playback. */}
    finally{samplingMemory=false;}
  }
  bool get preserveSourceQuality=>nativeState['qualityPolicy']=='cellular';
  void recordSourceHealth(bool success)=>playbackCore.record(sources,source,successful:success);
  int? nextSource(PlaybackFault fault)=>playbackCore.next(rows:sources,current:source,fault:fault,
    quality:requestedQuality,preserveQuality:preserveSourceQuality,manualSource:manualSelection);
  void logFault(Object e){
    lastFault=classifyPlaybackError(e).name;
    final storage=nativeState['storage'];
    final timings=nativeState['timing'];
    String number(Object? value)=>value is num&&value>=0?value.toString():'unknown';
    String identifier(Object? value)=>value is String&&RegExp(r'^[a-zA-Z][a-zA-Z0-9_-]{0,47}$').hasMatch(value)?value:'unknown';
    final detail=safePlaybackDetail(e);
    final nativeStage=identifier(nativeState['failureStage']);
    final stage=nativeStage=='unknown'?identifier(nativeState['status']):nativeStage;
    final nativeType=identifier(nativeState['failureType']);
    final type=nativeType=='unknown'?identifier(e.runtimeType.toString()):nativeType;
    lastFailureDetail='$detail; stage=$stage; type=$type; selectedBytes=${number(storage is Map?storage['selectedBytes']:null)}; freeBytes=${number(storage is Map?storage['usableBytes']:null)}; reserveBytes=${number(storage is Map?storage['reserveBytes']:null)}; metadataMs=${number(timings is Map?timings['metadataMs']:null)}';
    if(_performanceDiagnostics)debugPrint('IsmePlayback: failure transport=$transport fastStartup=$fastStartup phase=$phase category=$lastFault attempt=${recovery.total} elapsedMs=${startupClock.elapsedMilliseconds} $lastFailureDetail');
  }
  Future<void> start({int index=0,bool resetBudget=true,bool manual=false}) async {
    if(closed||!mounted)return;
    final old=pending;
    final n=++generation;
    cancelAttempt();subtitleSession.reset();audioRevision++;recommendedAudioId=null;audioTracks=[];watchdog?.cancel();saveTimer?.cancel();hide?.cancel();
    if(resetBudget){
      explicitSource=manual;recovery.reset();
      deviceProfile=PlaybackDeviceProfile.choose(tv:widget.engine.tv,lowRam:widget.engine.lowRam,
        ramMiB:widget.engine.ramMiB,emulator:widget.engine.emulator,memoryPressure:widget.engine.memoryPressure);
      lastFault='none';lastFailureDetail=null;if(player==null&&widget.engine.tv)wantsPlayback=_foreground;
    }
    syncPlaybackScreen(wantsPlayback);
    unawaited(_updateMediaSession());
    nativeState={};_resetNext();
    setState((){activePlaybackSource=null;busy=true;error=null;progress=0;source=index;controls=true;phase='Opening media';});
    if(old!=null){
      try{await widget.engine.stop();}catch(_){}
      try{await old;}catch(_){}
    }
    if(!active(n))return;
    final cancel=Completer<void>();cancellation=cancel;
    final job=load(n,index,cancel);
    pending=job;
    await job;
    if(identical(pending,job))pending=null;
  }
  Future<void> load(int n,int index,Completer<void> cancel) async {
    overallStartupClock..reset()..start();
    overallFirstFrameMs=null;
    final previous=player;
    if(previous!=null){
      rememberPosition(previous);
      if(active(n))setState(()=>player=null);else player=null;
      await save(previous);await disposePlayback(previous);
    }
    var candidate=index;
    final overall=DateTime.now().add(PlaybackCore.recoveryWindow);
    while(active(n)){
      recovery.record(candidate);
      startupClock..reset()..start();
      transport=DecoderPolicy.androidTransport;
      fastStartup=DecoderPolicy.fastStartupFor(transport);
      adaptiveBuffering=DecoderPolicy.adaptiveBufferingFor(transport);
      bufferUrgent=false;rebufferSince=null;rebufferCount=0;startupBufferTargetMs=startupBufferHoldMs=0;
      continuity.reset();sourceHealthRecorded=false;
      if(_performanceDiagnostics)debugPrint('IsmePlayback: transport=$transport fastStartup=$fastStartup adaptiveBuffering=$adaptiveBuffering stage=start attempt=${recovery.total} sourceIndex=$candidate');
      nativeReadyMs=probeMs=initializedMs=playRequestedMs=firstAdvanceMs=firstFrameMs=null;
      decoderMetrics={};lastMemorySample=null;
      deviceProfile=PlaybackDeviceProfile.choose(tv:widget.engine.tv,lowRam:widget.engine.lowRam,
        ramMiB:widget.engine.ramMiB,emulator:widget.engine.emulator,memoryPressure:widget.engine.memoryPressure);
      setState((){source=candidate;phase=recovery.total>1?'Recovering playback':'Preparing media';progress=0;nativeState={};});
      try{
        await attempt(n,candidate,cancel,overall);
        return;
      }catch(e){
        if(!active(n))return;
        logFault(e);
        final fault=classifyPlaybackError(e);
        if(fault==PlaybackFault.transient)recordSourceHealth(false);
        final storage=nativeState['storage'];
        final sourceRejected=storageFailureMessage(e)!=null&&storage is Map&&storage['sourceTooLarge']==true;
        final next=!qualitySwitching&&DateTime.now().isBefore(overall)
          ?(sourceRejected?playbackCore.nextForStorage(rows:sources,current:source,
              availableBytes:(storage['availableBytes'] as num?)?.toInt()??0,
              quality:requestedQuality,preserveQuality:preserveSourceQuality,manualSource:manualSelection):nextSource(fault))
          :null;
        if(_performanceDiagnostics){
          debugPrint('IsmePlayback: recovery category=${fault.name} currentIndex=$source nextIndex=${next??-1} candidates=${sources.length} manual=$manualSelection qualitySwitching=$qualitySwitching budgetExhausted=${recovery.exhausted} deadlineReached=${!DateTime.now().isBefore(overall)}');
        }
        if(fault==PlaybackFault.rejectedCandidate&&_performanceDiagnostics){
          debugPrint('IsmePlayback: identity-recovery rejectedIndex=$source nextIndex=${next??-1} candidates=${playbackCore.rank(sources,quality:requestedQuality,preserveQuality:preserveSourceQuality).length} attempts=${recovery.total}');
        }
        if(next==null){
          try{await widget.engine.stop();}catch(_){}
          if(active(n)){
            syncPlaybackScreen(false);
            if(_mediaLease){unawaited(_mediaCall('abandonFocus'));unawaited(_updateMediaSession());}
            setState((){error=storageFailureMessage(e)??runtimeFailureMessage(e)??'Unable to play this media after ${recovery.total} attempt(s). Retry or choose another source.';busy=false;phase='Stopped';});
          }
          return;
        }
        candidate=next;
        setState(()=>phase='Recovering playback');
        final transition=RecoveryBudget.transitionDelay(fault);
        if(transition>Duration.zero)await Future<void>.delayed(transition);
      }
    }
  }
  Future<void> attempt(int n,int index,Completer<void> cancel,DateTime overall) async {
    if(!active(n))return;
    final requestedMovie=_movie;
    final deadline=DateTime.now().add(const Duration(seconds:65));
    final key=widget.magnet.isEmpty?sourceKey(sources,index):null;
    if(widget.magnet.isEmpty&&playbackCore.identityRejected(sources,index)){
      throw const PlaybackFailure(PlaybackFault.internal,'Movie file identity unverified');
    }
    if(widget.magnet.isEmpty&&(sources.isNotEmpty||index!=0)&&key==null){
      throw const PlaybackFailure(PlaybackFault.internal,'Playback source selection unavailable');
    }
    // Identity mapping and date/key guards remain mandatory. Only the bounded
    // supplementary runtime lookup overlaps preparation; never adopt a decoder
    // before its result and the existing runtime check have been evaluated.
    final pendingRuntime=widget.magnet.isEmpty&&!requestedMovie.episodic&&_runtimeLookupId!=requestedMovie.id
        ?RuntimeLookup.start(()=>widget.engine.movieRuntime(requestedMovie)):null;
    final nativeGeneration=await widget.engine.start(_movie,magnet:widget.magnet,source:index,fastStartup:fastStartup,adaptiveBuffering:adaptiveBuffering,
      sourceKey:key,
      refreshSourceOrder:!widget.engine.tv&&widget.magnet.isEmpty&&sources.isEmpty&&recovery.total==1&&index==0);
    while(active(n)){
      if(DateTime.now().isAfter(deadline)||DateTime.now().isAfter(overall))throw const PlaybackFailure(PlaybackFault.transient,'Media readiness deadline exceeded');
      final state=await cancellable<Map<String,dynamic>>(widget.engine.status(),cancel);
      if(!active(n))return;
      if(!MediaIdentity.sessionFor(state,_movie.id,nativeGeneration)){
        if(_performanceDiagnostics)debugPrint('IsmePlayback: session-check idMatches=${state['id']==_movie.id} generationMatches=${state['generation']==nativeGeneration}');
        throw const PlaybackFailure(PlaybackFault.internal,'Playback session mismatch');
      }
      nativeState=state;
      final status=state['status'];
      if(state['sources'] is List && (state['sources'] as List).isNotEmpty){
        if(!MediaIdentity.resolvedFor(state,_movie.id,manual:widget.magnet.isNotEmpty)){
          throw const PlaybackFailure(PlaybackFault.internal,'Playback candidate identity mismatch');
        }
        sources=(state['sources'] as List).whereType<Map<String,dynamic>>().toList();
      }
      if(status=='error'){
        final rejected=playbackCore.rejectMetadataCandidate(state,mediaId:_movie.id,
          generation:nativeGeneration,index:index,requestedKey:key,manualMagnet:widget.magnet.isNotEmpty);
        if(rejected!=null)throw rejected;
        throw StateError(state['error']?.toString()??'Could not open media');
      }
      if(status=='ready'){
        if(!MediaIdentity.readyFor(state,_movie.id,manual:widget.magnet.isNotEmpty)){
          throw const PlaybackFailure(PlaybackFault.internal,'Playback identity mismatch');
        }
        nativeReadyMs=startupClock.elapsedMilliseconds;
        if(_performanceDiagnostics){
          final timing=state['timing'];
          if(timing is Map)debugPrint('IsmePlayback: nativeTiming resolvedMs=${timing['resolvedMs']} candidateResolvedMs=${timing['candidateResolvedMs']} retirementWaitMs=${timing['retirementWaitMs']} metadataMs=${timing['metadataMs']} readyMs=${timing['readyMs']}');
        }
        setState(()=>phase='Validating stream');
        if(pendingRuntime!=null){
          final clock=Stopwatch()..start();
          final expected=await cancellable(pendingRuntime.wait(),cancel);
          if(!active(n)||_movie.id!=requestedMovie.id)return;
          _expectedMovieRuntime=expected;
          _runtimeLookupId=requestedMovie.id;
          if(_performanceDiagnostics){
            debugPrint('IsmePlayback: runtimeGateWaitMs=${clock.elapsedMilliseconds} runtimeAvailable=${expected!=null}');
          }
        }
        final path=state['streamUrl'] as String?;
        if(path==null||!path.startsWith('/stream/video'))throw const PlaybackFailure(PlaybackFault.internal,'Invalid media endpoint');
        final directUri=Uri.tryParse(state['directUri']?.toString()??'');
        if(directUri==null||directUri.scheme!='content'||!directUri.host.endsWith('.directmedia')){
          throw const PlaybackFailure(PlaybackFault.internal,'Native Direct unavailable');
        }
        setState(()=>phase='Initializing player');
        if(kDebugMode)debugPrint('IsmePlayback: transport=$transport stage=initialize attempt=${recovery.total} sourceIndex=$index selectedBytes=${state['bytes']} readyMs=$nativeReadyMs probeMs=$probeMs');
        if(kDebugMode){
          final selected=sources.where((row)=>row['index']==state['selectedSource']).firstOrNull;
          final codec=selected?['codecHint'];
          final support=selected?['codecSupportHint'];
          const codecs=['AVC','HEVC','AV1','MPEG4','VP9','UNKNOWN'];
          const supportHints=['HARDWARE','SUPPORTED','LIMITED','UNKNOWN'];
          debugPrint('IsmePlayback: codecHint=${codecs.contains(codec)?codec:'UNKNOWN'} codecSupportHint=${supportHints.contains(support)?support:'UNKNOWN'}');
        }
        final CinemaDecoder c=ExoPlayerDecoder(VideoPlayerController.contentUri(directUri,
          videoPlayerOptions:VideoPlayerOptions(allowBackgroundPlayback:!widget.engine.tv,mixWithOthers:_mediaLease)));
        bool adopted=false;
        try{
          await cancellable(c.initialize().timeout(PlaybackCore.decoderOpenTimeout),cancel);
          if(!active(n))return;
          initializedMs=startupClock.elapsedMilliseconds;
          if(_performanceDiagnostics){
            // A native ready session has passed its label checks, not content
            // authentication. Never emit titles, file names, IDs or hashes.
            final mode=widget.magnet.isNotEmpty?'manual':_movie.episodic?'episode':'movie';
            final runtimeOrigin=MediaIdentity.catalogRuntime(_movie.runtime)!=null?'catalog':
                _expectedMovieRuntime!=null?'detail':'unavailable';
            debugPrint('IsmePlayback: identity-audit mode=$mode session=matched requestIdentity=${mode=='manual'?'not-catalog':'matched'} runtimeOrigin=${mode=='movie'?runtimeOrigin:'not-movie'} labelChecks=${mode=='movie'?'passed':'not-movie'}');
          }
          if(widget.magnet.isEmpty&&!_movie.episodic){
            final rejection=MediaIdentity.runtimeRejection(_expectedMovieRuntime,c.value.duration);
            if(_performanceDiagnostics)debugPrint('IsmePlayback: runtime-check expectedMs=${_expectedMovieRuntime?.inMilliseconds??-1} actualMs=${c.value.duration.inMilliseconds} result=${rejection??(_expectedMovieRuntime==null||c.value.duration<=Duration.zero?'unverified':'match')}');
            if(rejection!=null){
              if(rejection=='Movie runtime mismatch'){
                final rejected=state['selectedSource'];
                if(rejected is int&&rejected==source&&playbackCore.rejectIdentity(sources,rejected)){
                  throw PlaybackFailure(PlaybackFault.rejectedCandidate,rejection);
                }
              }
              throw PlaybackFailure(PlaybackFault.internal,rejection);
            }
          }
          // Unsupported optional controls must not make an otherwise
          // playable source fail when the Media3 decoder is adopted.
          if(playbackRate!=1){
            try{await cancellable(c.setRate(playbackRate),cancel);}
            catch(_){if(!active(n))return;playbackRate=1;}
          }
          if(playbackVolume!=100){
            try{await cancellable(c.setVolume(playbackVolume),cancel);}
            catch(_){if(!active(n))return;playbackVolume=100;}
          }
          if(!active(n))return;
          if(fastStartup&&!adaptiveBuffering)await cancellable(finishPriority(c),cancel);
          if(!active(n))return;
          final resuming=resume>Duration.zero&&resume<c.value.duration;
          if(resuming){
            final seekClock=Stopwatch()..start();
            if(kDebugMode)debugPrint('IsmePlayback: resume seekStartMs=${startupClock.elapsedMilliseconds} targetMs=${resume.inMilliseconds}');
            await cancellable(c.seekTo(resume).timeout(const Duration(seconds:15)),cancel);
            if(kDebugMode)debugPrint('IsmePlayback: resume seekCompleteMs=${seekClock.elapsedMilliseconds}');
          }
          if(!active(n))return;
          if(adaptiveBuffering)await prepareAdaptiveBuffer(c,n,cancel,overall,resuming);
          if(!active(n))return;
          if(fastStartup&&adaptiveBuffering&&!wantsPlayback)await cancellable(finishPriority(c),cancel);
          if(!active(n))return;
          // Subtitle discovery and audio preference are applied after adoption; neither blocks startup.
          if(!active(n))return;
          if(wantsPlayback){
            final focus=await cancellable(_requestMediaFocus(),cancel);
            if(!active(n))return;
            if(!focus){wantsPlayback=false;notice('Playback paused: audio focus unavailable.');}
            if(wantsPlayback){
              playRequestedMs=startupClock.elapsedMilliseconds;
              await cancellable(c.play(),cancel);
            }
          }
          if(!active(n))return;
          setState((){player=c;playerStartupPosition=c.value.position;waitingForPlayerFrame=false;playerClockStalled=false;
            activePlaybackSource=ActivePlaybackSource.fromState(state);
            source=activePlaybackSource?.index??index;busy=false;phase='Playing';});
          adopted=true;
          unawaited(_updateMediaSession(c));
          syncPlaybackScreen(wantsPlayback);
          lastPosition=c.value.position;playbackCore.progress.reset(lastPosition);
          saveTimer=Timer.periodic(const Duration(seconds:15),(_){final current=player;if(current!=null)unawaited(save(current));});
          watchdog=Timer.periodic(const Duration(seconds:2),(_)=>monitor(c,n));
          showControls(focus:true);
          unawaited(autoSubtitles(c,n));
          unawaited(applyAudioPreference(c,n));
          return;
        }finally{if(!adopted)await disposePlayback(c);}
      }
      setState((){phase=recovery.total>1?'Recovering playback':'Preparing media';progress=((state['progress'] as num?)?.round()??0).clamp(0,100).toInt();});
      // Short readiness polling only during startup; keep the byte-range probe.
      await cancellable(Future<void>.delayed(const Duration(milliseconds:250)),cancel);
    }
  }
  void monitor(CinemaDecoder c,int n){
    if(!active(n)||!identical(player,c)||busy)return;
    final v=c.value;
    if(v.hasError){
      debugPrint('IsmePlayback: recovery trigger=player-error generation=$n');
      watchdog?.cancel();
      unawaited(recoverPlayerError(c,n,v.errorDescription??'Playback error'));return;
    }
    if(firstFrameMs==null&&c.renderedFrameObserved){
      firstFrameMs=startupClock.elapsedMilliseconds;
      overallFirstFrameMs=overallStartupClock.elapsedMilliseconds;
      overallStartupClock.stop();
      if(_performanceDiagnostics)debugPrint('IsmePlayback: decoder=exo firstFrameObservedMs=$firstFrameMs totalStartupMs=$overallFirstFrameMs attempts=${recovery.total}');
      if(firstAdvanceMs!=null)startupClock.stop();
    }
    playbackCore.progress.observe(v.position,playing:wantsPlayback);
    final stalledFor=playbackCore.progress.stalledFor();
    final clockStalled=wantsPlayback&&(!widget.engine.tv||_foreground)&&!v.isCompleted&&stalledFor>=const Duration(seconds:4);
    if(!sourceHealthRecorded&&continuity.observe(v.position-lastPosition,
        playing:wantsPlayback&&v.isPlaying&&!v.isCompleted,buffering:v.isBuffering||clockStalled)){
      sourceHealthRecorded=true;recordSourceHealth(true);
      if(kDebugMode)debugPrint('IsmePlayback: source-health=stable sourceIndex=$source');
    }
    if(v.position!=lastPosition){
      if(firstAdvanceMs==null&&wantsPlayback&&v.isPlaying&&v.position>lastPosition){
        firstAdvanceMs=startupClock.elapsedMilliseconds;
        if(firstFrameMs!=null)startupClock.stop();
        if(fastStartup&&adaptiveBuffering)unawaited(finishPriority(c));
        if(_performanceDiagnostics)debugPrint('IsmePlayback: transport=$transport fastStartup=$fastStartup adaptiveBuffering=$adaptiveBuffering result=playing attempt=${recovery.total} readyMs=$nativeReadyMs probeMs=$probeMs initializedMs=$initializedMs playMs=$playRequestedMs firstAdvanceMs=$firstAdvanceMs startupBufferTargetMs=$startupBufferTargetMs startupBufferHoldMs=$startupBufferHoldMs');
      }
      lastPosition=v.position;resume=v.position;lastAdvance=DateTime.now();
    }
    sampleAdaptiveBuffer(c,clockStalled:clockStalled);
    unawaited(_updateMediaSession(c));
    unawaited(checkEngineHealth(c,n));
    unawaited(sampleDeviceMemory(c,n));
    _sampleNext(c,n);
    if(v.isCompleted){wantsPlayback=false;syncPlaybackScreen(false);if(_mediaLease)unawaited(_mediaCall('abandonFocus'));lastAdvance=DateTime.now();return;}
    if(!wantsPlayback){lastAdvance=DateTime.now();return;}
    final stalled=_foreground&&stalledFor>=const Duration(seconds:2);
    if(stalled!=playerClockStalled&&mounted)setState(()=>playerClockStalled=stalled);
    if((!widget.engine.tv||_foreground)&&stalledFor>PlaybackCore.stallTimeout){
      debugPrint('IsmePlayback: recovery trigger=stall generation=$n stalledMs=${stalledFor.inMilliseconds}');
      recoverRuntime(const PlaybackFailure(PlaybackFault.transient,'Playback stalled'));
    }
  }
  Future<void> checkEngineHealth(CinemaDecoder c,int n) async{
    if(checkingEngineHealth)return;
    checkingEngineHealth=true;
    try{
      final state=await widget.engine.status();
      if(!active(n)||busy||!identical(player,c))return;
      final nativeGeneration=nativeState['generation'];
      if(nativeGeneration is! int||!MediaIdentity.sessionFor(state,_movie.id,nativeGeneration)){
        recoverRuntime(const PlaybackFailure(PlaybackFault.internal,'Playback session mismatch'));
        return;
      }
      final peersChanged=playbackPeerLabel(nativeState)!=playbackPeerLabel(state);
      nativeState=state;
      final failure=state['error']?.toString();
      if(state['status']=='error'&&failure!=null&&storageFailureMessage(failure)!=null){
        recoverRuntime(PlaybackFailure(PlaybackFault.internal,failure));
      }else if(state['status']=='error'&&failure!=null&&wantsPlayback&&
          (c.value.isBuffering||playerClockStalled)){
        // A failed media session is not a decoder failure. Recover only when
        // playback is affected; an already buffered segment may still play.
        recoverRuntime(PlaybackFailure(classifyPlaybackError(failure),failure));
      }else if((diagnostics||(c.value.isBuffering&&peersChanged))&&mounted){
        setState((){});
      }
    }catch(_){/* Existing player watchdog handles transport errors. */}
    finally{checkingEngineHealth=false;}
  }
  Future<void> recoverPlayerError(CinemaDecoder c,int n,Object failure) async{
    if(classifyPlaybackError(failure)==PlaybackFault.unknown){
      try{
        final state=await widget.engine.status().timeout(const Duration(milliseconds:600));
        if(!active(n)||busy||!identical(player,c))return;
        if(state['directUri']==c.dataSource&&
            classifyWithNativeTimeout(failure,(state['lastDirectTimeoutAgeMs'] as num?)?.toInt())==PlaybackFault.transient){
          nativeState=state;
          failure=const PlaybackFailure(PlaybackFault.transient,'Media data deadline exceeded');
          if(kDebugMode)debugPrint('IsmePlayback: recovery evidence=native-data-timeout');
        }
      }catch(_){/* No evidence: retain the original error classification. */}
    }
    if(active(n)&&!busy&&identical(player,c))recoverRuntime(failure);
  }
  void recoverRuntime(Object failure){
    if(closed||busy)return;
    watchdog?.cancel();logFault(failure);
    debugPrint('IsmePlayback: runtime recovery generation=$generation category=$lastFault');
    final fault=classifyPlaybackError(failure);
    if(fault==PlaybackFault.transient)recordSourceHealth(false);
    final next=nextSource(fault);
    if(next!=null){unawaited(start(index:next,resetBudget:false));return;}
    final job=stopAfterFailure(message:storageFailureMessage(failure));
    pending=job;
    unawaited(job.whenComplete((){if(identical(pending,job))pending=null;}));
  }
  Future<void> stopAfterFailure({String? message}) async {
    if(closed||!mounted)return;
    syncPlaybackScreen(false);
    final n=++generation;subtitleSession.reset();cancelAttempt();saveTimer?.cancel();hide?.cancel();
    final c=player;
    setState((){player=null;activePlaybackSource=null;busy=true;phase='Stopping';});
    if(c!=null){rememberPosition(c);await save(c);await disposePlayback(c);}
    try{await widget.engine.stop();}catch(_){}
    if(active(n)&&_mediaLease){unawaited(_mediaCall('abandonFocus'));unawaited(_updateMediaSession());}
    if(active(n))setState((){busy=false;controls=true;phase='Stopped';error=message??'Playback could not recover. Retry or choose another source.';});
  }
  Future<void> showDiagnostics() async {
    if(!kDebugMode)return;
    setState(()=>diagnostics=!diagnostics);
    if(diagnostics){
      lastMemorySample=null;
      final c=player;if(c!=null)unawaited(sampleDeviceMemory(c,generation));
      try{final data=await widget.engine.audioDiagnostics();if(mounted&&!closed)setState(()=>audio=data);}catch(_){}
      try{final data=await widget.engine.memoryDiagnostics();if(mounted&&!closed)setState(()=>memoryMetrics=data);}catch(_){}
    }
  }
  Future<void> save(CinemaDecoder c) async {
    if(widget.magnet.isEmpty&&c.value.isInitialized){
      final position=c.value.hasError?resume:c.value.position;
      try{await widget.history.save(_movie,position,c.value.duration);}catch(_){}
    }
  }
  // Manual dismissal and idle timeout share the same animated visibility
  // state. Restore focus to the video so invisible buttons cannot be used.
  void hideControls(){
    hide?.cancel();
    if(!mounted||closed||leaving||!controls)return;
    setState(()=>controls=false);
    playerFocus.requestFocus();
  }
  void handleBack(){
    if(!currentRoute||settingsOpen)return;
    if(backHidesPlaybackControls(tv:widget.engine.tv,controlsVisible:controls,
        playbackReady:player?.value.isInitialized==true&&!busy&&error==null)){
      hideControls();
      return;
    }
    unawaited(leave());
  }
  void armControlsTimer(){
    hide?.cancel();
    if(!closed&&!settingsOpen&&!_touchLocked&&controls&&player?.value.isPlaying==true&&!_nextFocus.hasFocus&&!_creditsFocus.hasFocus){
      hide=Timer(const Duration(seconds:6),(){
        if(!mounted||closed||settingsOpen||player?.value.isPlaying!=true||_nextFocus.hasFocus||_creditsFocus.hasFocus)return;
        hideControls();
      });
    }
  }
  void showControls({bool focus=false}){
    if(!mounted||closed||leaving||(!widget.engine.tv&&_touchLocked))return;
    final reveal=!controls;
    if(reveal)setState(()=>controls=true);
    if((reveal||focus)&&player!=null&&!settingsOpen){
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(mounted&&!closed&&controls&&!settingsOpen){final target=lastControl;focusControl(target!=null&&target.context!=null&&target.canRequestFocus?target:playFocus);}
      });
    }
    armControlsTimer();
  }
  bool get currentRoute=>mounted&&!closed&&!leaving&&ModalRoute.of(context)?.isCurrent==true;
  bool fallbackRemote(KeyEvent event){
    if(!currentRoute||settingsOpen||isBackKey(event.logicalKey))return false;
    if(event is KeyDownEvent||event is KeyRepeatEvent){
      // Descendant shortcuts can consume directional keys before the parent
      // receives them. Renew visibility independently, without consuming them.
      if(controls)armControlsTimer();
      if(!playerFocus.hasFocus){
        playerFocus.requestFocus();
        if(controls){showControls(focus:true);return false;}
        return handleRemote(event)==KeyEventResult.handled;
      }
    }
    return false;
  }
  KeyEventResult handleRemote(KeyEvent event){
    if(!currentRoute||settingsOpen)return KeyEventResult.ignored;
    if(event is! KeyDownEvent&&event is! KeyRepeatEvent)return KeyEventResult.ignored;
    final key=event.logicalKey;
    final repeat=event is KeyRepeatEvent;
    if(isBackKey(key))return KeyEventResult.ignored;
    if(key==LogicalKeyboardKey.mediaPlayPause||key==LogicalKeyboardKey.mediaPlay||
        key==LogicalKeyboardKey.mediaPause||key==LogicalKeyboardKey.space){
      if(!repeat){
        if(key==LogicalKeyboardKey.mediaPlay){unawaited(setPlaying(true));}
        else if(key==LogicalKeyboardKey.mediaPause){unawaited(setPlaying(false));}
        else{unawaited(toggle());}
      }
      return KeyEventResult.handled;
    }
    if(key==LogicalKeyboardKey.mediaFastForward||key==LogicalKeyboardKey.mediaRewind){
      unawaited(seek(key==LogicalKeyboardKey.mediaFastForward?10:-10));
      return KeyEventResult.handled;
    }
    if(_showNext&&(_nextFocus.hasFocus||_creditsFocus.hasFocus)&&widget.engine.tv){
      if(!controls&&(key==LogicalKeyboardKey.arrowUp||key==LogicalKeyboardKey.arrowDown)){
        showControls(focus:true);return KeyEventResult.handled;
      }
      if(moveControl(key))return KeyEventResult.handled;
      return KeyEventResult.ignored;
    }
    if(!controls){
      if(key==LogicalKeyboardKey.arrowLeft||key==LogicalKeyboardKey.arrowRight){
        unawaited(seek(key==LogicalKeyboardKey.arrowRight?10:-10));return KeyEventResult.handled;
      }
      if(key==LogicalKeyboardKey.select||key==LogicalKeyboardKey.enter||
          key==LogicalKeyboardKey.arrowDown||key==LogicalKeyboardKey.arrowUp){
        showControls(focus:true);return KeyEventResult.handled;
      }
    }
    if(controls){armControlsTimer();if(widget.engine.tv&&moveControl(key))return KeyEventResult.handled;}
    return KeyEventResult.ignored;
  }
  late final _screenGuard=PlaybackScreenGuard(widget.engine.setPlaybackScreenOn,
    onFailure:()=>debugPrint('IsmeScreenAwake: native screen state not acknowledged'));
  void syncPlaybackScreen(bool active){
    _screenGuard.update(active&&_foreground&&!closed&&AppPreferences.awake(widget.history.prefs));
  }
  Future<void> setPlaying(bool value) async{
    final c=player;if(c==null||closed||busy)return;
    if(value&&!(await _requestMediaFocus())){
      if(mounted&&!closed)notice('Playback paused: audio focus unavailable.');
      return;
    }
    if(!mounted||closed||!identical(c,player))return;
    setState((){wantsPlayback=value;playerClockStalled=false;});lastAdvance=DateTime.now();
    if(!value&&adaptiveBuffering){bufferUrgent=false;unawaited(sendBufferUrgency(c,false));if(fastStartup)unawaited(finishPriority(c));}
    syncPlaybackScreen(value);
    if(!value){_stopCountdown();_nextGate.reset();_cancelPreparation();if(c.value.isCompleted)setState(()=>_nextDismissed=true);}
    try{
      if(value){if(c.value.isCompleted){_markSeek(Duration.zero,c.value.duration);await c.seekTo(Duration.zero);}await c.play();}
      else{await c.pause();if(_mediaLease)await _mediaCall('abandonFocus');}
      unawaited(_updateMediaSession(c));
    }catch(e){if(identical(c,player)&&!closed)recoverRuntime(e);}
    if(identical(c,player))showControls();
  }
  Future<void> toggle() => setPlaying(!wantsPlayback);
  Future<void> seek(int seconds) async {
    final c=player;if(c==null||closed||busy)return;
    final target=(c.value.position.inMilliseconds+seconds*1000).clamp(0,c.value.duration.inMilliseconds).toInt();
    lastAdvance=DateTime.now();
    setState(()=>_markSeek(Duration(milliseconds:target),c.value.duration));
    showControls();
    try{await c.seekTo(Duration(milliseconds:target));}
    catch(e){if(!closed&&identical(c,player))recoverRuntime(e);}
  }
  bool samePlayer(CinemaDecoder c,int n)=>active(n)&&identical(c,player);
  Future<bool> applyExternalSubtitle(CinemaDecoder c,int revision,Map<String,dynamic> track,{bool Function()? skipIf}) =>
    subtitleSession.select(revision,track['id'] as int,widget.engine.caption,label:subtitleTrackLabel(track),
      beforeOverlay:()async{
        if(skipIf?.call()==true)throw StateError('Preferred embedded subtitle already active');
        await c.suspendEmbeddedSubtitles();
      });
  Future<bool> applyLocalSubtitle(CinemaDecoder c,int revision,String text)=>
    subtitleSession.select(revision,-5,(_)async=>text,label:'Local subtitle',
      beforeOverlay:c.suspendEmbeddedSubtitles);
  Future<void> autoSubtitles(CinemaDecoder c,int n) async{
    final revision=subtitleSession.begin();
    final language=subtitleLanguage;
    if(!samePlayer(c,n))return;
    final savedOffsetMs = SubtitleChoiceStore.offsetMsOf(manualSubtitleChoice);
    subtitleSession.setOffset(Duration(milliseconds: savedOffsetMs));
    final manual=manualSubtitleChoice;
    if(manual!=null&&manual['off']==true){
      await c.selectSubtitle('no');
      subtitleSession.clear(revision);
      if(samePlayer(c,n)&&subtitleSession.isCurrent(revision))setState((){});
      return;
    }
    c.startSubtitles(language);
    if(language=='off'&&(manual==null||manual['off']==true))return;
    bool valid()=>samePlayer(c,n)&&subtitleSession.isCurrent(revision);
    final local=localSubtitleText;
    if(local!=null){
      try{if(await applyLocalSubtitle(c,revision,local)&&valid()){setState((){});return;}}catch(_){if(!valid())return;}
    }
    // Wait for ExoPlayer embedded tracks to be discovered and automatically
    // selected before considering external OpenSubtitles tracks. Without this,
    // resumed/continued videos can lose the race to a cached or fast external
    // track and disable the synced embedded subtitle.
    if(c.supportsEmbeddedSubtitles){
      await c.waitForEmbeddedSubtitles(language:language);
      if(!valid())return;
    }
    if(manual!=null&&manual['embedded']==true&&c.supportsEmbeddedSubtitles){
      final wantedName=manual['name']?.toString();
      final wantedLang=manual['lang']?.toString();
      final exactEmbedded=c.embeddedSubtitles.where((t)=>t.title==wantedName&&t.language==wantedLang).firstOrNull;
      final langEmbedded=exactEmbedded??(wantedLang!=null&&wantedLang.isNotEmpty
        ? c.embeddedSubtitles.where((t)=>t.language==wantedLang&&preferredEmbeddedSubtitle([t],wantedLang)).firstOrNull
        : null);
      if(langEmbedded!=null){try{await c.selectSubtitle(langEmbedded.id);if(valid())setState((){});return;}catch(_){if(!valid())return;}}
    }
    if(widget.magnet.isNotEmpty)return;
    bool preferredActive(){
      final track=c.activeSubtitle;
      return track!=null&&preferredEmbeddedSubtitle([track],language);
    }
    final wantsExternal=manual!=null&&manual['embedded']!=true&&manual['name']!=null;
    if(!wantsExternal&&preferredActive())return;
    final tracks=await SubtitlePolicy.discover(widget.engine.subtitles,valid:valid);
    if(!valid())return;
    final ranked=subtitleCandidates(tracks,language);
    final exact=wantsExternal?ranked.where((t)=>t['name']==manual['name']&&t['lang']==manual['lang']).firstOrNull:null;
    if(exact==null&&preferredActive())return;
    final candidates=[if(exact!=null)exact,...ranked.where((t)=>t!=exact)];
    final applied=await SubtitlePolicy.select(candidates,valid:valid,
      skip:(track)=>track!=exact&&preferredActive(),
      apply:(track)=>applyExternalSubtitle(c,revision,track,skipIf:track==exact?null:preferredActive));
    if(applied&&valid()){setState((){});return;}
    if(valid()&&kDebugMode)debugPrint('IsmePlayback: auto external subtitles unavailable; embedded fallback retained');
  }
  void notice(String message){
    if(mounted&&!closed)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
  }
  Future<T?> settingsDialog<T>(WidgetBuilder builder) async{
    if(settingsOpen||!currentRoute)return null;
    settingsOpen=true;hide?.cancel();
    try{
      if(!widget.engine.tv)return await showModalBottomSheet<T>(context:context,isScrollControlled:true,showDragHandle:true,
        builder:(ctx)=>SafeArea(child:ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(ctx).height*.82),
          child:SingleChildScrollView(child:builder(ctx)))));
      return await showDialog<T>(context:context,builder:(ctx)=>Shortcuts(shortcuts:const {SingleActivator(LogicalKeyboardKey.select):ActivateIntent(),SingleActivator(LogicalKeyboardKey.enter):ActivateIntent()},child:builder(ctx)));}
    finally{settingsOpen=false;if(mounted&&!closed&&currentRoute)showControls(focus:true);}
  }
  Future<void> captions() async {
    final c=player;final n=generation;if(c==null||settingsOpen)return;
    hide?.cancel();
    // Show a focusable menu immediately, while provider discovery runs.
    final tracksFuture=widget.magnet.isEmpty?widget.engine.subtitles():Future.value(<Map<String,dynamic>>[]);
    try {
      final choice=await playerPanel<Map<String,dynamic>>('Subtitles',Builder(builder:(ctx)=>ListenableBuilder(
        listenable:Listenable.merge([subtitleSession,c.subtitleUpdates]),builder:(_,__)=>Column(
          mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Padding(padding:const EdgeInsets.fromLTRB(16,4,16,8),child:Text('Active: $activeSubtitleLabel',
            style:const TextStyle(color:CinemaColors.muted,fontSize:13))),
          ListTile(autofocus:true,leading:const Icon(Icons.format_size),title:const Text('Subtitle size'),
            subtitle:Text(subtitleSizes[subtitleSize]),trailing:const Icon(Icons.chevron_right),
            onTap:()=>Navigator.pop(ctx,{'id':-2})),
          ListTile(leading:const Icon(Icons.tune),title:const Text('Subtitle sync'),
            subtitle:Text(subtitleSession.hasOverlay
              ? SubtitleSession.formatOffset(subtitleSession.offset)
              : 'External/local subtitles only'),
            trailing:const Icon(Icons.chevron_right),
            onTap:()=>Navigator.pop(ctx,{'id':-6})),
          ListTile(leading:const Icon(Icons.auto_awesome),title:const Text('Automatic'),
            onTap:()=>Navigator.pop(ctx,{'id':-3})),
          ListTile(leading:const Icon(Icons.folder_open),title:const Text('Open subtitle file (SRT/VTT)'),
            onTap:()=>Navigator.pop(ctx,{'id':-5})),
          ListTile(leading:const Icon(Icons.closed_caption_disabled),title:const Text('Off'),
            trailing:activeSubtitleLabel=='Off'?const Icon(Icons.check):null,
            onTap:()=>Navigator.pop(ctx,{'id':-1,'lang':'off'})),
          if(c.supportsEmbeddedSubtitles&&c.embeddedSubtitles.isNotEmpty)...[
            const Divider(),
            const Padding(padding:EdgeInsets.fromLTRB(16,8,16,4),
              child:Text('Embedded subtitles',style:TextStyle(fontWeight:FontWeight.w600))),
            for(final track in c.embeddedSubtitles)ListTile(
              title:Text([track.title??'Track ${track.id}',if((track.language??'').isNotEmpty)track.language!].join(' · ')),
              trailing:captionId==null&&c.activeSubtitle?.id==track.id?const Icon(Icons.check):null,
              onTap:()=>Navigator.pop(ctx,{'id':-4,'trackId':track.id,'name':track.title,'lang':track.language,'embedded':true})),
          ],
          const Divider(),
          const Padding(padding:EdgeInsets.fromLTRB(16,8,16,4),
            child:Text('External subtitles',style:TextStyle(fontWeight:FontWeight.w600))),
          FutureBuilder<List<Map<String,dynamic>>>(future:tracksFuture,builder:(_,snapshot){
            if(snapshot.hasError)return const Padding(padding:EdgeInsets.all(16),child:Text('Subtitles unavailable'));
            if(!snapshot.hasData)return const Padding(padding:EdgeInsets.all(16),child:LinearProgressIndicator());
            final tracks=snapshot.data!;
            if(tracks.isEmpty)return const Padding(padding:EdgeInsets.all(16),child:Text('No external subtitles found'));
            return Column(mainAxisSize:MainAxisSize.min,children:[
              for(final track in tracks.take(60))ListTile(
                title:Text(subtitleTrackLabel(track).isEmpty?'Subtitle':subtitleTrackLabel(track),
                  maxLines:2,overflow:TextOverflow.ellipsis),
                trailing:track['id']==captionId?const Icon(Icons.check):null,
                onTap:()=>Navigator.pop(ctx,track)),
            ]);
          }),
        ]))));
      if(choice==null||!samePlayer(c,n))return;
      final id=choice['id'] as int;
      if(id==-2){await chooseSubtitleSize();return;}
      if(id==-6){await chooseSubtitleSync();return;}
      final revision=subtitleSession.begin();
      if(id==-5){
        final raw=await widget.engine.pickSubtitle();
        if(raw==null||!samePlayer(c,n)||!subtitleSession.isCurrent(revision))return;
        final text=normalizeSubtitleText(raw);
        if(await applyLocalSubtitle(c,revision,text)&&samePlayer(c,n)&&subtitleSession.isCurrent(revision)){
          localSubtitleText=text;manualSubtitleChoice=null;
          if(subtitleLanguage=='off')await widget.history.prefs.setString(AppPreferences.subtitleLanguageKey,'eng');
          if(samePlayer(c,n))setState((){});
        }
        return;
      }
      if(id==-3){
        localSubtitleText=null;manualSubtitleChoice=null;
        subtitleSession.setOffset(Duration.zero);
        subtitleSession.clear(revision);
        if(widget.magnet.isEmpty)await SubtitleChoiceStore.clear(widget.history.prefs,_movie.id);
        if(subtitleLanguage=='off')await widget.history.prefs.setString(AppPreferences.subtitleLanguageKey,'eng');
        if(samePlayer(c,n)&&subtitleSession.isCurrent(revision))unawaited(autoSubtitles(c,n));
        return;
      }
      bool applied;
      if(id==-1||id==-4){
        await c.selectSubtitle(id==-1?'no':choice['trackId'] as String);
        applied=subtitleSession.clear(revision);
      }else{
        applied=await applyExternalSubtitle(c,revision,choice);
      }
      if(applied&&samePlayer(c,n)&&subtitleSession.isCurrent(revision)){
        localSubtitleText=null;
        if(id==-1){
          subtitleSession.setOffset(Duration.zero);
          manualSubtitleChoice={'off':true,'offsetMs':0};
          if(widget.magnet.isEmpty){
            await SubtitleChoiceStore.save(widget.history.prefs,_movie.id,off:true);
          }
        }else{
          if(id==-4)subtitleSession.setOffset(Duration.zero);
          manualSubtitleChoice={
            'off':false,
            'embedded':id==-4,
            if(choice['name']!=null)'name':choice['name'],
            if(choice['lang']!=null)'lang':choice['lang'],
            'offsetMs':subtitleSession.offset.inMilliseconds,
          };
          if(widget.magnet.isEmpty){
            await SubtitleChoiceStore.save(widget.history.prefs,_movie.id,
              embedded:id==-4,name:choice['name']?.toString(),lang:choice['lang']?.toString(),
              offsetMs:subtitleSession.offset.inMilliseconds);
          }
        }
        setState((){});
        debugPrint('IsmePlayback: subtitle selection applied generation=$n');
        await widget.history.prefs.setString(AppPreferences.subtitleLanguageKey,
          id==-1?'off':AppPreferences.language(choice['lang']?.toString()));
      }
    }catch(_){if(samePlayer(c,n))notice('Subtitles unavailable.');}
    finally{if(samePlayer(c,n))showControls();}
  }
  Future<void> chooseSubtitleSync() async {
    if (!subtitleSession.hasOverlay) {
      notice('Subtitle sync adjusts external or local subtitles. Embedded subtitles follow the video track.');
      return;
    }
    await playerPanel<void>('Subtitle sync', Builder(builder: (ctx) => ListenableBuilder(
      listenable: subtitleSession,
      builder: (_, __) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              'Current offset: ${SubtitleSession.formatOffset(subtitleSession.offset)}\n'
              'Use negative values if subtitles appear late, positive if early.',
              style: const TextStyle(color: CinemaColors.muted, fontSize: 13),
            ),
          ),
          for (final step in const <({String label, Duration delta})>[
            (label: 'Earlier -1.0s', delta: Duration(milliseconds: -1000)),
            (label: 'Earlier -0.5s', delta: Duration(milliseconds: -500)),
            (label: 'Earlier -0.25s', delta: Duration(milliseconds: -250)),
            (label: 'Later +0.25s', delta: Duration(milliseconds: 250)),
            (label: 'Later +0.5s', delta: Duration(milliseconds: 500)),
            (label: 'Later +1.0s', delta: Duration(milliseconds: 1000)),
          ])
            ListTile(
              autofocus: step.delta == const Duration(milliseconds: -500),
              title: Text(step.label),
              onTap: () => subtitleSession.shiftOffset(step.delta),
            ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text('Reset (0.0s)'),
            onTap: () => subtitleSession.setOffset(Duration.zero),
          ),
          ListTile(
            leading: const Icon(Icons.check),
            title: const Text('Done'),
            onTap: () => Navigator.pop(ctx),
          ),
        ],
      ),
    )));
    if (!mounted || closed) return;
    final offsetMs = subtitleSession.offset.inMilliseconds;
    manualSubtitleChoice = {
      if (manualSubtitleChoice != null) ...manualSubtitleChoice!,
      'offsetMs': offsetMs,
    };
    if (widget.magnet.isEmpty) {
      await SubtitleChoiceStore.save(widget.history.prefs, _movie.id, offsetMs: offsetMs);
    }
    if (mounted && !closed) setState(() {});
  }
  Future<void> chooseSubtitleSize() async {
    final value=await playerPanel<int>('Subtitle size',Builder(builder:(ctx)=>Column(mainAxisSize:MainAxisSize.min,children:[
      for(var i=0;i<subtitleSizes.length;i++)
        ListTile(autofocus:i==subtitleSize,title:Text(subtitleSizes[i],style:TextStyle(fontSize:16.0+i*3)),
          trailing:i==subtitleSize?const Icon(Icons.check):null,onTap:()=>Navigator.pop(ctx,i)),
    ])));
    if(value==null||!mounted||closed)return;
    await widget.history.prefs.setInt(AppPreferences.subtitleSizeKey,value);
    if(mounted&&!closed)setState((){});
  }
  Future<void> applyAudioPreference(CinemaDecoder c,int n) async{
    if(!samePlayer(c,n))return;
    final revision=++audioRevision;
    bool valid()=>samePlayer(c,n)&&revision==audioRevision;
    try{
      if(!c.isAudioTrackSupportAvailable())return;
      final tracks=await c.getAudioTracks();
      if(!valid())return;
      recommendedAudioId=preferredAudioTrack(tracks,AppPreferences.audio(widget.history.prefs))?.id;
      // IDs belong to the current media instance. Preserve a manual
      // preference using metadata rather than assuming an old ID is valid.
      final chosen=tracks.where((t)=>audioTrackLabel(t)==audioChoice).firstOrNull??preferredAudioTrack(tracks,AppPreferences.audio(widget.history.prefs));
      if(chosen!=null&&!chosen.isSelected&&!settingsOpen){
        await c.selectAudioTrack(chosen.id);
      }
      if(!valid())return;
      final refreshed=await c.getAudioTracks();
      if(valid())setState(()=>audioTracks=refreshed);
    }catch(_){if(kDebugMode)debugPrint('IsmePlayback: audio track discovery unavailable');}
  }
  Future<void> chooseAudio() async{
    final c=player;final n=generation;if(c==null||settingsOpen)return;
    if(!c.isAudioTrackSupportAvailable()){notice('Audio track selection is unavailable on this device.');return;}
    final revision=++audioRevision;
    final tracksFuture=c.getAudioTracks();
    try{
      final choice=await settingsDialog<String>((ctx)=>SimpleDialog(
        title:const Text('Audio tracks'),children:[
          const Padding(padding:EdgeInsets.fromLTRB(20,0,20,8),child:Text('Choose an audio track already included in the video.')),
          FutureBuilder<List<VideoAudioTrack>>(future:tracksFuture,builder:(_,snapshot){
            if(snapshot.hasError)return const Padding(padding:EdgeInsets.all(16),child:Text('Could not read audio tracks.'));
            if(!snapshot.hasData)return const Padding(padding:EdgeInsets.all(16),child:LinearProgressIndicator());
            final tracks=snapshot.data!;
            if(tracks.isEmpty)return const Padding(padding:EdgeInsets.all(16),child:Text('No selectable audio tracks.'));
            return SizedBox(width:420,child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:300),child:ListView(shrinkWrap:true,children:[
              TextButton(autofocus:audioChoice==null,onPressed:()=>Navigator.pop(ctx,''),child:Text(audioChoice==null?'Automatic preference (active)':'Automatic preference')),
              for(final track in tracks)TextButton(autofocus:audioChoice!=null&&track.isSelected,onPressed:()=>Navigator.pop(ctx,track.id),
                child:Text('${audioTrackLabel(track).isEmpty?'Audio track ${tracks.indexOf(track)+1}':audioTrackLabel(track)}${track.isSelected?' (selected)':''}'))
            ])));
          }),
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))
        ]));
      if(choice==null||!samePlayer(c,n)||revision!=audioRevision)return;
      final available=await tracksFuture;
      if(!samePlayer(c,n)||revision!=audioRevision)return;
      final picked=choice.isEmpty?(available.where((t)=>t.id==recommendedAudioId).firstOrNull??compatibleAudioTrack(available)):available.where((t)=>t.id==choice).firstOrNull;
      if(picked==null)return;
      if(!picked.isSelected)await c.selectAudioTrack(picked.id);
      if(!samePlayer(c,n)||revision!=audioRevision)return;
      audioChoice=choice.isEmpty?null:audioTrackLabel(picked);
      final tracks=await c.getAudioTracks();
      if(samePlayer(c,n)&&revision==audioRevision)setState(()=>audioTracks=tracks);
    }catch(_){if(samePlayer(c,n))notice('Could not switch audio track.');}
    finally{if(samePlayer(c,n))showControls();}
  }
  Future<T?> playerPanel<T>(String title,Widget child)async{
    if(settingsOpen||!currentRoute)return null;
    settingsOpen=true;hide?.cancel();
    try{return await showPlayerPanel<T>(context,title:title,child:child,tv:widget.engine.tv);}
    finally{settingsOpen=false;if(mounted&&!closed&&currentRoute)showControls(focus:true);}
  }
  Future<void> chooseSource() async {
    final current=activePlaybackSource,c=player,n=generation;
    final choice=await playerPanel<QualityChoice>('Quality',PlayerQualityMenu(
      rows:playbackCore.rank(sources,preserveQuality:preserveSourceQuality),current:current?.index??source,requested:requestedQuality,exact:explicitSource,
      details:current!=null&&c!=null?current.details(c.value.size.width,c.value.size.height):''));
    if(!active(n)||leaving||choice==null||qualitySwitching)return;
    final selected=choice.indexIn(sources);
    if(selected==null||playbackCore.identityRejected(sources,selected)){notice('The selected source is no longer available.');return;}
    final oldQuality=requestedQuality;
    final changed=requestedQuality!=choice.quality||explicitSource!=choice.exact;
    requestedQuality=choice.quality;
    if(!changed&&current!=null&&selected==current.index){showControls();return;}
    final previousKey=current?.index==null?null:sourceKey(sources,current!.index!);
    final previousPosition=c?.value.position;
    final previousPlaying=wantsPlayback;
    final previousQuality=oldQuality;
    final previousExact=explicitSource;
    qualitySwitching=true;
    try{
      await start(index:selected,manual:choice.exact);
      if(!active(n+1)||error==null||previousKey==null||previousPosition==null)return;
      final previous=QualityChoice(null,0,key:previousKey).indexIn(sources);
      if(previous==null)return;
      resume=previousPosition;wantsPlayback=previousPlaying;
      requestedQuality=previousQuality;
      await start(index:previous,manual:previousExact);
      if(active(n+2)&&error==null)notice('Quality switch failed. Previous source restored.');
    }finally{qualitySwitching=false;}
  }
  Future<void> switchBadSource()async{
    if(leaving||qualitySwitching||sources.isEmpty)return;
    final current=activePlaybackSource?.index??source;
    final currentKey=sourceKey(sources,current);
    SourceReports.reportInBackground(
      stateImdbId:nativeState['imdbId'],mediaId:_movie.id,downloadKey:currentKey);
    final next=playbackCore.switchBadSource(
      rows:sources,current:current,quality:requestedQuality,preserveQuality:preserveSourceQuality);
    if(next==null){
      notice('No other sources available for this title.');
      return;
    }
    final nextRow=qualityCandidates(sources,null).where((r)=>r['index']==next).firstOrNull;
    if(requestedQuality!=null&&nextRow!=null&&sourceQuality(nextRow)!=requestedQuality){
      requestedQuality=null;
    }
    final c=player;
    if(c!=null)resume=c.value.position;
    notice('Switching to next source…');
    qualitySwitching=true;
    try{
      await start(index:next,manual:false);
    }finally{qualitySwitching=false;}
  }
  Future<void> showPlayerSettings()async{
    final c=player,n=generation;
    if(c==null)return;
    final action=await playerPanel<String>('Settings',Builder(builder:(ctx)=>Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(title:Text(_movie.title,maxLines:2,overflow:TextOverflow.ellipsis),
        subtitle:Text(activePlaybackSource?.details(c.value.size.width,c.value.size.height)??'',maxLines:3,overflow:TextOverflow.ellipsis)),
      const Divider(),
      ListTile(leading:const Icon(Icons.speed),title:const Text('Speed'),subtitle:Text('$playbackRate×'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'speed')),
      ListTile(autofocus:true,leading:const Icon(Icons.signal_cellular_alt),title:const Text('Quality'),
        subtitle:Text(explicitSource?'Manual source':requestedQuality??'Automatic'),trailing:const Icon(Icons.chevron_right),
        onTap:()=>Navigator.pop(ctx,'quality')),
      if(sources.length>1)ListTile(leading:const Icon(Icons.swap_horiz),title:const Text('Bad quality or audio? Switch source'),
        subtitle:const Text('Skip this copy and try the next source'),
        onTap:()=>Navigator.pop(ctx,'switch_bad')),
      ListTile(leading:const Icon(Icons.audiotrack),title:const Text('Audio'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'audio')),
      ListTile(leading:const Icon(Icons.closed_caption_outlined),title:const Text('Subtitles'),subtitle:Text(activeSubtitleLabel),
        trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'subtitles')),
      ListTile(leading:const Icon(Icons.aspect_ratio),title:const Text('Picture size'),subtitle:Text(fillPicture?'Fill screen':'Fit screen'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'picture')),
      ListTile(leading:const Icon(Icons.volume_up),title:const Text('Volume'),subtitle:Text('${playbackVolume.round()}%'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'volume')),
    ])));
    if(!active(n)||action==null)return;
    if(action=='quality')await chooseSource();
    if(action=='switch_bad')await switchBadSource();
    if(action=='audio')await chooseAudio();
    if(action=='subtitles')await captions();
    if(action=='picture'){
      final value=await playerPanel<bool>('Picture size',Builder(builder:(ctx)=>Column(mainAxisSize:MainAxisSize.min,children:[
        for(final fill in [false,true])ListTile(title:Text(fill?'Fill screen':'Fit screen'),trailing:fill==fillPicture?const Icon(Icons.check):null,
          autofocus:fill==fillPicture,onTap:()=>Navigator.pop(ctx,fill)),
      ])));
      if(active(n)&&value!=null)setState(()=>fillPicture=value);
    }
    if(action=='speed'||action=='volume'){
      final speed=action=='speed';
      final value=await playerPanel<double>(speed?'Speed':'Volume',Builder(builder:(ctx)=>Column(mainAxisSize:MainAxisSize.min,children:[
        for(final value in (speed?<double>[.5,.75,1,1.25,1.5,2]:<double>[0,25,50,75,100]))
          ListTile(title:Text(speed?'${value}×':'${value.round()}%'),
            trailing:value==(speed?playbackRate:playbackVolume)?const Icon(Icons.check):null,
            autofocus:value==(speed?playbackRate:playbackVolume),onTap:()=>Navigator.pop(ctx,value)),
      ])));
      if(!samePlayer(c,n)||value==null)return;
      try{
        if(speed){await c.setRate(value);if(samePlayer(c,n))setState(()=>playbackRate=value);}
        else{await c.setVolume(value);if(samePlayer(c,n))setState(()=>playbackVolume=value);}
      }catch(_){if(samePlayer(c,n))notice('This setting could not be applied on this decoder.');}
    }
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(closed)return;
    _foreground=widget.engine.tv?state==AppLifecycleState.resumed:playbackVisible(state);
    if(!_foreground){
      syncPlaybackScreen(false);_stopCountdown();_nextGate.reset();_cancelPreparation();
      final c=player;
      if(c!=null)unawaited(save(c));
    }else{
      syncPlaybackScreen(wantsPlayback);
    }
    if(pauseForLifecycle(state,tv:widget.engine.tv)){
      wantsPlayback=false;final c=player;
      if(c!=null){if(adaptiveBuffering){bufferUrgent=false;unawaited(sendBufferUrgency(c,false));if(fastStartup)unawaited(finishPriority(c));}unawaited(c.pause());}
    }
    if(mounted)setState((){});
  }
  Future<void> shutdown() async {
    if(closed)return;_screenGuard.dispose();closed=true;
    generation++;subtitleSession.reset();cancelAttempt();hide?.cancel();saveTimer?.cancel();watchdog?.cancel();_stopCountdown();_cancelPreparation();
    if(!widget.engine.tv){_mediaChannel.setMethodCallHandler(null);await _mediaCall('stop');_mediaLease=false;}
    final c=player;player=null;
    if(c!=null){await save(c);try{await disposePlayback(c);}catch(_){}}
    // Cancel engine while a pending initialization/poll is in flight.
    try{await widget.engine.stop();}catch(_){}
    final job=pending;if(job!=null){try{await job;}catch(_){}}
    try{await widget.engine.stop();}catch(_){}
  }
  Future<void> leave() async {
    if(leaving||!currentRoute)return;
    setState(()=>leaving=true);
    try{await shutdown();}
    finally{
      await _restoreMobileDisplay();
      if(mounted)popCurrentPage(context);
    }
  }
  @override void dispose(){unawaited(widget.engine.setPlaybackActive(false));HardwareKeyboard.instance.removeHandler(fallbackRemote);WidgetsBinding.instance.removeObserver(this);unawaited(shutdown());subtitleSession.dispose();unawaited(_restoreMobileDisplay());playerFocus.dispose();for(final node in [retryFocus,otherSourceFocus,playFocus,backFocus,debugFocus,seekFocus,rewindFocus,forwardFocus,ccFocus,audioFocus,switchSourceFocus,sourceFocus,_nextFocus,_creditsFocus,_skipIntroFocus]){node.dispose();}super.dispose();}
  String clock(Duration d){final h=d.inHours,m=d.inMinutes.remainder(60).toString().padLeft(2,'0'),s=d.inSeconds.remainder(60).toString().padLeft(2,'0');return h>0?'$h:$m:$s':'$m:$s';}
  Widget diagnosticsPanel(VideoPlayerValue? v){
    final position=v?.position??resume;
    final buffered=v?.buffered.where((r)=>r.start<=position&&r.end>=position).fold<int>(0,(max,r){
      final ms=(r.end-position).inMilliseconds;return ms>max?ms:max;
    })??0;
    final timings=nativeState['timing'];
    final storage=nativeState['storage'];
    String ms(Object? value)=>value is num&&value>=0?'${value} ms':'—';
    String mib(Object? value)=>value is num&&value>=0?'${(value/1048576).round()} MiB':'—';
    final rows=<String,String>{
      'Resolve / metadata': '${ms(timings is Map?timings['resolvedMs']:null)} / ${ms(timings is Map?timings['metadataMs']:null)}',
      'Ready / probe / init': '${ms(nativeReadyMs)} / ${ms(probeMs)} / ${ms(initializedMs)}',
      'Play / first advance': '${ms(playRequestedMs)} / ${ms(firstAdvanceMs)}',
      'First rendered frame (observed)':ms(firstFrameMs),
      'Total startup (all attempts)':ms(overallFirstFrameMs),
      'Resolve / cache retirement wait':'${ms(timings is Map?timings['candidateResolvedMs']:null)} / ${ms(timings is Map?timings['retirementWaitMs']:null)}',
      'Free / reserved': '${mib(storage is Map?storage['usableBytes']:null)} / ${mib(storage is Map?storage['reserveBytes']:null)}',
      'Selected / allocated': '${mib(storage is Map?storage['selectedBytes']:null)} / ${mib(storage is Map?storage['allocatedBytes']:null)}',
      'Decoder':'ExoPlayer / Media3',
      'Device profile':deviceProfile.label,
      'Device RAM':'${widget.engine.ramMiB} MiB',
      'Available RAM':memoryMetrics['availableMiB'] is num?'${memoryMetrics['availableMiB']} MiB':'—',
      'Memory pressure':widget.engine.memoryPressure?'Yes':'No',
      'Dropped frames':decoderMetrics['droppedFrames']?.toString()??'Unavailable',
      'Decoder dropped frames':decoderMetrics['decoderDroppedFrames']?.toString()??'Unavailable',
      'Transport':transport,
      if(!widget.engine.tv&&nativeState['qualityPolicy'] is String)'Quality preference':nativeState['qualityPolicy'] as String,
      if(adaptiveBuffering)'Adaptive buffer':'${startupBufferTargetMs} ms target / ${startupBufferHoldMs} ms hold',
      if(adaptiveBuffering)'Buffer urgency':'$bufferUrgent',
      'Rebuffer events':'$rebufferCount',
      'Download rate':nativeState['downloadSpeed'] is num?'${((nativeState['downloadSpeed'] as num)/1024).round()} KiB/s':'—',
      'Subtitle renderer':'Media3 cues / Flutter overlay',
      'Embedded tracks':'${player?.embeddedSubtitles.length??0}',
      'Subtitle active':activeSubtitleLabel,
      'Phase':phase,'Attempts':'${recovery.total}/${RecoveryBudget.maxAttempts}',
      'Last error':lastFault,'Engine':nativeState['status']?.toString()??'—',
      if(lastFailureDetail!=null)'Failure detail':lastFailureDetail!,
      'Resolution':v==null?'—':'${v.size.width.round()} × ${v.size.height.round()}',
      'Buffer ahead':'${(buffered/1000).toStringAsFixed(1)} s',
      'Output sample rate':audio['sampleRate']?.toString()??'Unavailable',
      'Output frames/buffer':audio['framesPerBuffer']?.toString()??'Unavailable',
      'Audio track':audioTracks.where((t)=>t.isSelected).map(audioTrackLabel).firstOrNull??'Unavailable',
      'Audio underruns':'See Logcat',
    };
    return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Playback diagnostics',style:TextStyle(fontWeight:FontWeight.bold)),
      for(final row in rows.entries) Padding(padding:const EdgeInsets.only(top:4),
        child:Text('${row.key}: ${row.value}',style:const TextStyle(fontSize:12)))
    ]);
  }
  Widget controlButton(FocusNode node,String label,IconData icon,VoidCallback action,{bool compact=false}){
    return Focus(canRequestFocus:false,onFocusChange:(value){
      if(value){lastControl=node;if(bottomNodes.contains(node))lastBottom=node;armControlsTimer();}
    },child:IconButton(focusNode:node,tooltip:label,onPressed:action,icon:Icon(icon),
      iconSize:widget.engine.tv?28:23,
      style:ButtonStyle(
        minimumSize:WidgetStatePropertyAll(Size(widget.engine.tv&&!compact?54:44,widget.engine.tv&&!compact?54:44)),
        backgroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.focused)?const Color(0x55FFFFFF):Colors.transparent),
        foregroundColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.focused)?CinemaColors.accent:CinemaColors.ink),
      )));
  }
  Widget controlOverlay(Widget child,{required bool top}){
    final visible=controls&&!leaving;
    return ExcludeFocus(excluding:!visible,child:IgnorePointer(ignoring:!visible,
      child:AnimatedSlide(duration:motion,curve:Curves.easeOutCubic,
        offset:visible?Offset.zero:Offset(0,top?-.12:.12),
        child:AnimatedOpacity(duration:motion,curve:Curves.easeOutCubic,opacity:visible?1:0,child:child))));
  }
  Widget loadingView({required String caption,bool peersUnavailable=false})=>MinimalPlaybackLoading(
    caption:caption,large:widget.engine.tv,
    peerCaption:connectedPeerCaption(nativeState,unavailable:peersUnavailable||leaving||
      phase=='Stopping'||phase=='Opening next episode'));
  Widget nextEpisodeOverlay(){
    final next=_next!;
    final tv=widget.engine.tv;
    final remaining=_countdown;
    final screen=MediaQuery.sizeOf(context);
    final width=(screen.width*(tv ? .42 : (screen.width<screen.height ? .78 : .38))).clamp(150.0,tv?300.0:280.0).toDouble();
    final identity=EpisodeIdentity.parse(next);
    return Positioned(right:tv?32:12,bottom:controls?(tv?124:132):24,
      child:ConstrainedBox(constraints:BoxConstraints(maxWidth:width),
        child:Material(color:const Color(0xF0222220),borderRadius:BorderRadius.circular(12),clipBehavior:Clip.antiAlias,
          child:Padding(padding:const EdgeInsets.all(10),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if(MediaQuery.sizeOf(context).height>420)AspectRatio(aspectRatio:16/9,child:ClipRRect(borderRadius:BorderRadius.circular(8),
              child:CinemaArt(next.art,cacheWidth:480))),
            const SizedBox(height:6),
            Text('UP NEXT${identity==null?'':' · S${identity.season} E${identity.episode}'}',
              style:const TextStyle(color:CinemaColors.accent,fontSize:10,fontWeight:FontWeight.w700,letterSpacing:1)),
            const SizedBox(height:3),
            Text(next.episodeTitle.isEmpty?next.title:next.episodeTitle,maxLines:2,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:tv?17:14,fontWeight:FontWeight.w600)),
            const SizedBox(height:7),
            if(remaining!=null)LinearProgressIndicator(value:(5-remaining)/5,backgroundColor:const Color(0xFF444444)),
            const SizedBox(height:7),
            FilledButton(focusNode:_nextFocus,onPressed:_playNext,child:Text(remaining==null?'Play next':'Next episode in ${remaining}s')),
            TextButton(focusNode:_creditsFocus,onPressed:_watchCredits,child:const Text('Watch credits')),
          ])))));
  }
  Widget progressBar(CinemaDecoder c,VideoPlayerValue v){
    final tv=widget.engine.tv;
    final max=v.duration.inMilliseconds>0?v.duration.inMilliseconds.toDouble():1.0;
    if(!tv)return Slider(value:(_scrubTarget??v.position).inMilliseconds.clamp(0,max).toDouble(),max:max,
      onChangeStart:(n){hide?.cancel();setState(()=>_scrubTarget=Duration(milliseconds:n.round()));},
      onChanged:(n){setState(()=>_scrubTarget=Duration(milliseconds:n.round()));},
      onChangeEnd:(n){
        final target=Duration(milliseconds:n.round());
        setState((){_scrubTarget=null;_markSeek(target,c.value.duration);});
        unawaited(c.seekTo(target));showControls();
      });
    final slider=Slider(value:v.position.inMilliseconds.clamp(0,max).toDouble(),max:max,
      onChanged:(n){lastAdvance=DateTime.now();final target=Duration(milliseconds:n.round());_markSeek(target,c.value.duration);unawaited(c.seekTo(target));showControls();if(mounted)setState((){});});
    // A TV's slider must not consume up/down as value-changing keys.
    // Own its focus explicitly and keep the underlying touch slider usable.
    return Focus(focusNode:seekFocus,onFocusChange:(focused){
      if(focused){lastControl=seekFocus;armControlsTimer();}
      if(mounted)setState((){});
    },onKeyEvent:(_,event){
      if(event is KeyDownEvent||event is KeyRepeatEvent){
        final key=event.logicalKey;
        if(key==LogicalKeyboardKey.select||key==LogicalKeyboardKey.enter)return KeyEventResult.handled;
        return handleRemote(event);
      }
      return KeyEventResult.ignored;
    },child:AnimatedContainer(duration:motion,
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),
        color:seekFocus.hasFocus?const Color(0x22FFFFFF):Colors.transparent),
      child:ExcludeFocus(child:slider)));
  }
  Widget _touchButton(String label,IconData icon,VoidCallback action,{double size=24})=>IconButton(
    tooltip:label,onPressed:action,icon:Icon(icon,size:size),style:IconButton.styleFrom(
      foregroundColor:CinemaColors.ink,minimumSize:const Size(48,48),tapTargetSize:MaterialTapTargetSize.padded));
  Widget _touchCenter(VideoPlayerValue v)=>controlOverlay(Row(mainAxisAlignment:MainAxisAlignment.center,children:[
    _touchButton('Back 10 seconds',Icons.replay_10,()=>seek(-10),size:30),
    const SizedBox(width:12),
    IconButton.filled(onPressed:toggle,tooltip:v.isPlaying?'Pause':'Play',icon:Icon(v.isPlaying?Icons.pause:Icons.play_arrow,size:38),
      style:IconButton.styleFrom(backgroundColor:const Color(0x55FFFFFF),foregroundColor:CinemaColors.ink,minimumSize:const Size(68,68))),
    const SizedBox(width:12),
    _touchButton('Forward 10 seconds',Icons.forward_10,()=>seek(10),size:30),
  ]),top:false);
  Widget playbackSelectionSummary(VideoPlayerValue v){
    final resolution=playbackResolution(v.size.width,v.size.height);
    final source=activePlaybackSource;
    return Padding(padding:const EdgeInsets.symmetric(horizontal:8),child:Row(children:[
      Expanded(child:Text('CC: $activeSubtitleLabel',maxLines:1,overflow:TextOverflow.ellipsis,
        style:TextStyle(fontSize:widget.engine.tv?13:11,color:CinemaColors.muted))),
      if(source!=null)...[
        const SizedBox(width:12),
        Expanded(child:Text(resolution.isNotEmpty?resolution:source.label,maxLines:1,overflow:TextOverflow.ellipsis,
          textAlign:TextAlign.end,style:TextStyle(fontSize:widget.engine.tv?13:11,color:CinemaColors.muted))),
      ],
    ]));
  }
  Widget _touchBottom(CinemaDecoder c,VideoPlayerValue v)=>controlOverlay(Container(
    decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
      colors:[Colors.transparent,Color(0xDD000000),CinemaColors.black])),
    padding:const EdgeInsets.fromLTRB(12,12,12,6),child:Column(mainAxisSize:MainAxisSize.min,children:[
      Row(children:[
        Text(clock(_scrubTarget??v.position),style:const TextStyle(fontSize:12)),
        Expanded(child:progressBar(c,v)),Text(clock(v.duration),style:const TextStyle(fontSize:12)),
      ]),
      playbackSelectionSummary(v),
      Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
        _touchButton('Subtitles',Icons.closed_caption_outlined,captions),
        _touchButton('Audio tracks',Icons.audiotrack,chooseAudio),
        if(sources.length>1)_touchButton('Switch source',Icons.swap_horiz,()=>unawaited(switchBadSource())),
        _touchButton('Player settings',Icons.settings,showPlayerSettings),
        _touchButton(_mobileFullscreen?'Exit fullscreen':'Fullscreen',_mobileFullscreen?Icons.fullscreen_exit:Icons.fullscreen,()=>unawaited(_toggleFullscreen())),
      ]),
    ])),top:false);
  Widget playbackControls(CinemaDecoder c,VideoPlayerValue v){
    final tv=widget.engine.tv;
    if(!tv)return _touchBottom(c,v);
    return controlOverlay(Container(
      decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
        colors:[Colors.transparent,Color(0xCC000000),CinemaColors.black],stops:[0,.55,1])),
      padding:EdgeInsets.fromLTRB(tv?32:12,24,tv?32:12,tv?16:8),
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        Row(children:[
          Text(clock(v.position),style:const TextStyle(fontSize:13)),
          Expanded(child:progressBar(c,v)),
          Text(clock(v.duration),style:const TextStyle(fontSize:13)),
        ]),
        playbackSelectionSummary(v),
        Wrap(alignment:WrapAlignment.center,spacing:tv?12:4,children:[
          controlButton(rewindFocus,'Back 10 seconds',Icons.replay_10,()=>seek(-10)),
          controlButton(playFocus,v.isPlaying?'Pause':'Play',v.isPlaying?Icons.pause:Icons.play_arrow,toggle),
          controlButton(forwardFocus,'Forward 10 seconds',Icons.forward_10,()=>seek(10)),
          controlButton(ccFocus,'Subtitles',Icons.closed_caption,captions),
          controlButton(audioFocus,'Audio tracks',Icons.audiotrack,chooseAudio),
          if(sources.length>1)controlButton(switchSourceFocus,'Switch source',Icons.swap_horiz,()=>unawaited(switchBadSource())),
          controlButton(sourceFocus,'Player settings',Icons.settings,showPlayerSettings),
        ]),
      ])),top:false);
  }
  @override Widget build(BuildContext context){
    final c=player;
    return BackNavigationScope(onBack:handleBack,
      child:Scaffold(backgroundColor:CinemaColors.black,body:SafeArea(child:Focus(
      focusNode:playerFocus,autofocus:true,onKeyEvent:(_,event)=>handleRemote(event),
      child:Shortcuts(shortcuts:const {SingleActivator(LogicalKeyboardKey.select):ActivateIntent(),SingleActivator(LogicalKeyboardKey.enter):ActivateIntent()},child:Stack(fit:StackFit.expand,children:[
        if(c!=null&&!leaving)GestureDetector(behavior:widget.engine.tv?HitTestBehavior.deferToChild:HitTestBehavior.opaque,
          onTap:widget.engine.tv?showControls:_touchTap,
          onDoubleTapDown:widget.engine.tv||_touchLocked?null:(details)=>_doubleTapX=details.localPosition.dx,
          onDoubleTap:widget.engine.tv||_touchLocked?null:(){
            final x=_doubleTapX;if(x==null)return;
            unawaited(seek(x<MediaQuery.sizeOf(context).width/2?-10:10));
          },
          child:fillPicture?LayoutBuilder(builder:(context,constraints){
            final width=c.value.size.width>0?c.value.size.width:16.0;
            final height=c.value.size.height>0?c.value.size.height:9.0;
            final sx=constraints.maxWidth/width,sy=constraints.maxHeight/height;
            final scale=sx>sy?sx:sy;
            return ClipRect(child:SizedBox.expand(child:FittedBox(fit:BoxFit.cover,
              child:SizedBox(width:width,height:height,child:c.surface(subtitleFontSize:
                captionFontSizeFor(subtitleSize,tv:widget.engine.tv,renderScale:scale))))));
          }):Center(child:AspectRatio(aspectRatio:c.value.aspectRatio,child:c.surface(subtitleFontSize:captionFontSize)))),
        if(busy||leaving)loadingView(caption:loadingCaption),
        if(error!=null&&!leaving)Center(child:Padding(padding:const EdgeInsets.all(32),child:Column(mainAxisSize:MainAxisSize.min,children:[
          PlaybackMascot(pose:IsmePlaybackPose.failed,size:(MediaQuery.sizeOf(context).height*.22).clamp(48.0,120.0).toDouble()),
          Text(error!,textAlign:TextAlign.center),
          if(_performanceDiagnostics&&lastFailureDetail!=null)Padding(padding:const EdgeInsets.only(top:8),
            child:Text(lastFailureDetail!.split(';').take(3).join(';'),textAlign:TextAlign.center,style:const TextStyle(fontSize:12,color:Colors.white70))),
          const SizedBox(height:16),FilledButton(focusNode:retryFocus,autofocus:true,onPressed:playbackCore.identityRejected(sources,source)?null:()=>start(index:source,manual:explicitSource),child:const Text('Retry')),
          if(playbackCore.rank(sources,preserveQuality:preserveSourceQuality).isNotEmpty)TextButton(focusNode:otherSourceFocus,onPressed:chooseSource,child:const Text('Other source'))
        ]))),
        if(c!=null&&!leaving&&!_inPip)ListenableBuilder(listenable:Listenable.merge([c,subtitleSession]),builder:(_,__){
          final v=c.value;
          final caption=captionId!=null?subtitleSession.textAt(v.position):c.embeddedCaptionText;
          final bitmap=captionId==null?c.embeddedCaptionBitmap:null;
          return Stack(children:[
          if(v.hasError)Positioned.fill(child:loadingView(caption:'Checking playback…',peersUnavailable:true)),
          if(!busy)Positioned.fill(child:PlayerBufferingIndicator(key:ObjectKey(c),value:v,initialPosition:playerStartupPosition,
            wantsPlayback:wantsPlayback,foreground:_foreground,frameRendered:firstFrameMs!=null,
            waitingForFrame:waitingForPlayerFrame,clockStalled:playerClockStalled,
            loadingContent:loadingView(caption:firstFrameMs==null?'Starting playback…':'Buffering playback…'),
            alignment:!widget.engine.tv&&controls&&!_touchLocked?const Alignment(0,-.48):Alignment.center)),
          if(bitmap!=null)Align(alignment:const Alignment(0,.76),child:ConstrainedBox(
            constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(context).width*.85,maxHeight:MediaQuery.sizeOf(context).height*.32),
            child:Image.memory(bitmap,gaplessPlayback:true,fit:BoxFit.contain))),
          if(caption.isNotEmpty)AnimatedAlign(duration:motion,curve:Curves.easeOutCubic,
            alignment:controls?const Alignment(0,.34):const Alignment(0,.84),
            child:ConstrainedBox(constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(context).width*.88),
              child:Container(color:const Color(0xCC000000),padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
                child:Text(caption,textAlign:TextAlign.center,style:TextStyle(fontSize:captionFontSize,height:1.25))))),
          if(!widget.engine.tv&&!_touchLocked&&!_showNext)Center(child:_touchCenter(v)),
          if(SkipIntroPolicy.visible(episodic:_episodic,position:v.position,duration:v.duration,dismissed:_introSkipped)&&!_showNext&&!busy&&(widget.engine.tv||!_touchLocked))
            Positioned(right:widget.engine.tv?32:16,bottom:controls?(widget.engine.tv?132:118):24,
              child:FilledButton.tonalIcon(focusNode:_skipIntroFocus,onPressed:()=>unawaited(_skipIntro(c)),
                icon:const Icon(Icons.fast_forward_rounded,size:18),label:const Text('Skip Intro'))),
          if(widget.engine.tv||!_touchLocked)Positioned(left:0,right:0,bottom:0,child:playbackControls(c,v)),
        ]);}),
        if(!leaving&&!_inPip&&(widget.engine.tv||!_touchLocked))Positioned(left:0,top:0,right:0,child:controlOverlay(Container(
          decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
            colors:[Color(0xDD000000),Colors.transparent])),
          padding:EdgeInsets.fromLTRB(widget.engine.tv?24:8,8,widget.engine.tv?24:8,22),
          child:Row(children:[
            controlButton(backFocus,'Back',Icons.arrow_back,(){
              unawaited(leave());
            },compact:true),
            Expanded(child:Text(_movie.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600))),
            if(!widget.engine.tv&&c!=null)_touchButton('Lock controls',Icons.lock_open,_toggleLock),
            if(kDebugMode)controlButton(debugFocus,'Playback diagnostics',Icons.bug_report_outlined,showDiagnostics,compact:true),
          ])),top:true)),
        if(_touchLocked&&!widget.engine.tv&&!leaving)Positioned(top:8,right:8,child:IconButton.filledTonal(
          tooltip:'Unlock controls',onPressed:_toggleLock,icon:const Icon(Icons.lock))),
        if(_showNext&&c!=null&&(widget.engine.tv||!_touchLocked))nextEpisodeOverlay(),
        if(kDebugMode&&diagnostics&&!leaving)Positioned(top:64,right:16,bottom:16,child:IgnorePointer(child:Align(alignment:Alignment.topRight,child:Container(width:300,padding:const EdgeInsets.all(12),color:const Color(0xE611110F),child:SingleChildScrollView(child:c==null?diagnosticsPanel(null):ValueListenableBuilder<VideoPlayerValue>(valueListenable:c,builder:(_,v,__)=>diagnosticsPanel(v)))))))
      ]))))));
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'desktop_style.dart';
import 'live_peer_session.dart';
import 'playback_preferences.dart';
import 'sports_browse.dart';
import 'sports_catalog.dart';
import 'live_sources.dart';
import 'ace_live.dart';
import 'ace_search_dialog.dart';
import 'event_broadcast_page.dart';
import 'ace_runtime.dart';
import 'live_p2p_notice.dart';
import 'live_playback_failure.dart';
import 'ace_stream_readiness.dart';

/// Fixed, provider-published test feeds. No sports discovery.
enum DesktopLiveDemo {
  hls('HLS', 'https://demo.unified-streaming.com/k8s/live/scte35.isml/.m3u8'),
  dash('MPEG-DASH', 'https://demo.unified-streaming.com/k8s/live/scte35.isml/.mpd'),
  peerHls('Peer-assisted HLS', 'https://demo.unified-streaming.com/k8s/live/scte35.isml/.m3u8');

  const DesktopLiveDemo(this.label, this.url);
  final String label;
  final String url;
}

class DesktopLivePage extends StatelessWidget {
  const DesktopLivePage({super.key, required this.onPlay, this.catalog, this.onAuthorizedStream,this.prefs,this.onAcePlay});
  final ValueChanged<AceLiveResult>? onAcePlay;
  final SharedPreferences? prefs;
  final ValueChanged<DesktopLiveDemo> onPlay;
  final SportsCatalog? catalog;
  final void Function(DesktopLiveDemo, Uri)? onAuthorizedStream;

  Future<void> _searchNetwork(BuildContext context)async{
    final result=await showDialog<AceLiveResult>(context:context,builder:(_)=>AceSearchDialog(prefs:prefs));
    if(context.mounted&&result!=null)onAcePlay?.call(result);
  }

  Future<void> _watchEvent(BuildContext context,SportsEvent event,Future<LiveFeed?> Function() resolveFeed)async{
    final preferences=prefs??await SharedPreferences.getInstance();
    if(!context.mounted)return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder:(_)=>DesktopLivePlayer(demo:DesktopLiveDemo.hls,prefs:preferences,
        event:event,resolveEventFeed:resolveFeed)));
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
      padding: const EdgeInsets.all(DesktopStyle.gutter),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [
        Row(children:[
          const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Livestream',style:TextStyle(fontSize:34,fontWeight:FontWeight.w700)),
            SizedBox(height:4),
            Text('Your front row to the world of sports.',style:TextStyle(color:DesktopStyle.muted)),
          ])),
          if(onAcePlay!=null)FilledButton.icon(onPressed:()=>_searchNetwork(context),
            icon:const Icon(Icons.search),label:const Text('Search live network')),
        ]),
        const SizedBox(height:28),
        SportsBrowse(catalog:catalog,prefs:prefs,onSearch:onAcePlay==null?null:()=>_searchNetwork(context),
          onWatchEvent:onAcePlay==null&&onAuthorizedStream==null?null:(event,resolve)=>_watchEvent(context,event,resolve),
          onPlaySource:onAuthorizedStream==null?null:(feed)=>
          onAuthorizedStream!(feed.protocol==LiveProtocol.hls?DesktopLiveDemo.hls:DesktopLiveDemo.dash,feed.uri)),
        const SizedBox(height:28),
        const Divider(),
        const SizedBox(height:12),
        ExpansionTile(
          key:const PageStorageKey('live-advanced-playback'),
          tilePadding:EdgeInsets.zero,
          childrenPadding:const EdgeInsets.only(top:12,bottom:16),
          expandedCrossAxisAlignment:CrossAxisAlignment.start,
          title:const Text('Advanced playback & diagnostics',style:TextStyle(fontWeight:FontWeight.w600)),
          leading:const Icon(Icons.tune),
          children:[
        const SizedBox(height:24),
        const Divider(),
        const SizedBox(height:16),
        const Text('Playback engine tests',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
        const SizedBox(height:12),
        const Wrap(spacing: 8, runSpacing: 8, children: [
          DesktopTag('Experimental', highlighted: true),
          DesktopTag('Direct HTTP fallback'),
          DesktopTag('Experimental transport'),
        ]),
        const SizedBox(height: 24),
        const Text('Unified Streaming test channel',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        const Text('This is a public test channel, not a sports broadcast.'),
        const SizedBox(height: 16),
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (final demo in DesktopLiveDemo.values)
            FilledButton.icon(
              key: ValueKey('live-${demo.name}'),
              onPressed: () => onPlay(demo),
              icon: const Icon(Icons.play_arrow),
              label: Text('Play ${demo.label}'),
            ),
        ]),
        const SizedBox(height: 16),
        const Text('Test modes use the existing playback engines. Normal live network discovery is handled automatically.',
          style: TextStyle(color: DesktopStyle.muted)),
          ],
        ),
      ]),
  );
}

Uri? parseAuthorizedLiveManifest(String raw,DesktopLiveDemo engine){
  if(engine==DesktopLiveDemo.peerHls)return null;
  final uri=Uri.tryParse(raw.trim());
  if(uri==null||uri.scheme!='https'||uri.host.isEmpty||uri.userInfo.isNotEmpty||uri.hasFragment)return null;
  final suffix=engine==DesktopLiveDemo.hls?'.m3u8':'.mpd';
  return uri.path.toLowerCase().endsWith(suffix)?uri:null;
}

class DesktopLivePlayer extends StatefulWidget {
  const DesktopLivePlayer({super.key, required this.demo, required this.prefs,this.authorizedManifest,this.aceInfohash,this.aceTitle,this.event,this.resolveEventFeed}) : assert(authorizedManifest==null||demo!=DesktopLiveDemo.peerHls),assert(aceInfohash==null||(authorizedManifest==null&&demo==DesktopLiveDemo.hls));
  final String? aceInfohash,aceTitle;
  final SportsEvent? event;
  final Future<LiveFeed?> Function()? resolveEventFeed;
  final Uri? authorizedManifest;
  final DesktopLiveDemo demo;
  final SharedPreferences prefs;

  @override
  State<DesktopLivePlayer> createState() => _DesktopLivePlayerState();
}

class _DesktopLivePlayerState extends State<DesktopLivePlayer> {
  late final Player _player;
  late final VideoController _controller;
  StreamSubscription<String>? _errors;
  StreamSubscription<Duration>? _position;
  final _progress=LivePlaybackProgress();
  bool _mediaRequested=false;
  Timer? _startupTimer, _pollTimer;
  LivePeerSession? _session;
  AceLiveClient? _aceClient;
  AceLiveSession? _aceSession;
  LiveTraffic? _traffic;
  DateTime? _lastSample;
  double? _downloadRate, _uploadRate;
  bool _polling = false, _opening = true, _started = false;
  String? _error, _transportNotice;
  String? _activeAceHash,_activeAceTitle;
  LiveFeed? _eventFeed;
  bool _choosing=false,_waitingP2p=false,_hasDiscovery=false,_recovering=false;
  Future<void>? _openTask,_stopTask;
  String _playbackStage='Opening live player';
  String? _readinessDetail;
  int _eventAttempt=0;
  List<String> _broadcasterLabels=const [];

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player);
    _errors = _player.stream.error.listen((message) {
      if(!_mediaRequested||(!_opening&&!_started))return;
      _fail(describeLiveMediaError(message));
    });
    _position = _player.stream.position.listen((position) {
      if (!mounted || !_mediaRequested || _error != null || _started || !_opening || _choosing || _recovering) return;
      if(!_progress.observe(position))return;
      _startupTimer?.cancel();
      setState(() { _started = true; _opening = false; _playbackStage='Playback progressing'; });
    });
    _activeAceHash=widget.aceInfohash;
    _activeAceTitle=widget.aceTitle;
    if(widget.event==null)_startupTimer=Timer(const Duration(seconds:45),_fail);
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_poll()));
    final event=widget.event;
    if(event!=null){
      _broadcasterLabels=event.broadcasterLabels;
      unawaited(_resolveEvent());
      unawaited(_loadBroadcasters(event));
    }else unawaited(_beginOpen());
  }

  Future<void> _loadBroadcasters(SportsEvent event)async{
    final catalog=SportsCatalog();
    try{
      final labels=await catalog.broadcasterLabels(event);
      if(mounted)setState(()=>_broadcasterLabels=labels);
    }finally{catalog.close();}
  }

  Future<void> _resolveEvent()async{
    final attempt=++_eventAttempt;
    setState((){_opening=true;_choosing=false;_waitingP2p=false;});
    LiveFeed? feed;
    try{
      final resolve=widget.resolveEventFeed;
      if(resolve!=null)feed=await resolve().timeout(const Duration(seconds:20));
    }catch(_){}
    if(!mounted||attempt!=_eventAttempt||_error!=null)return;
    if(feed==null){
      setState((){_opening=false;_choosing=true;_hasDiscovery=true;});
      return;
    }
    _eventFeed=feed;
    if(feed.protocol==LiveProtocol.ace&&!liveP2pAcknowledged(widget.prefs)){
      setState((){_opening=false;_waitingP2p=true;});
      return;
    }
    await _startMappedFeed(feed);
  }

  Future<void> _enableMappedP2p()async{
    final feed=_eventFeed;
    if(!_waitingP2p||feed==null)return;
    setState((){_waitingP2p=false;_opening=true;});
    await acknowledgeLiveP2p(widget.prefs);
    if(!mounted||_error!=null)return;
    await _startMappedFeed(feed);
  }

  Future<void> _startMappedFeed(LiveFeed feed)async{
    if(feed.protocol==LiveProtocol.ace){
      final hash=feed.aceInfohash;
      if(hash==null){_fail();return;}
      setState((){_activeAceHash=hash;_activeAceTitle=feed.label;});
    }
    _startupTimer?.cancel();
    _startupTimer=Timer(const Duration(seconds:45),_fail);
    await _beginOpen();
  }

  void _selectEventBroadcast(AceLiveResult result){
    if(!mounted||!_choosing||_error!=null||!AceLiveClient.validHash(result.infohash))return;
    setState((){
      _activeAceHash=result.infohash;
      _activeAceTitle=result.name;
      _choosing=false;
      _opening=true;
    });
    _startupTimer?.cancel();
    _startupTimer=Timer(const Duration(seconds:45),_fail);
    unawaited(_beginOpen());
  }

  Future<void> _beginOpen(){
    _readinessDetail=null;
    final task=_open();
    _openTask=task;
    return task;
  }

  Future<void> _open() async {
    if(widget.event!=null&&_activeAceHash==null&&
        (_eventFeed==null||_eventFeed!.protocol==LiveProtocol.ace)){_fail();return;}
    var url = _eventFeed?.uri.toString() ?? widget.authorizedManifest?.toString() ?? widget.demo.url;
    if(_activeAceHash!=null){
      final client=AceLiveClient();
      try{
        _playbackStage='Checking Ace Stream engine';
        final status=await AceRuntime.ensureReady();
        if(status!=AceRuntimeStatus.ready){
          client.close();
          _fail('Ace Stream engine is not ready (${status.name}).');
          return;
        }
        if(!mounted||_error!=null){client.close();return;}
        _playbackStage='Requesting live session';
        _startupTimer?.cancel();
        _startupTimer=Timer(const Duration(seconds:40),_fail);
        final session=await client.start(_activeAceHash!);
        if(!mounted||_error!=null){
          try{await client.stop(session.command);}finally{client.close();}
          return;
        }
        _aceClient=client;
        _aceSession=session;
        url=session.playback.toString();
      }catch(error){
        client.close();
        _fail(error is TimeoutException?'Ace Stream did not return a live session before the timeout.':
          error is AceEngineRejected?'Ace Stream rejected the live session request.':
          error is FormatException?'Ace Stream returned an invalid or unsupported live session.':
          'Ace Stream could not create a live session.');
        return;
      }
      try{
        final session=_aceSession!;
        _startupTimer?.cancel();
        _startupTimer=Timer(const Duration(seconds:25),_fail);
        setState(()=>_playbackStage='Checking local HLS playlist');
        final check=await AceStreamReadiness().waitForPlaylist(session.playback,
          cancelled:()=>!mounted||_error!=null,
          onAttempt:(result){
            if(!mounted||_error!=null)return;
            final detail='Playlist check ${result.attempt}/4: ${result.message}';
            debugPrint('Live playback: $detail');
            setState(()=>_readinessDetail=detail);
          });
        if(!mounted||_error!=null)return;
        if(!check.ready){
          _fail(check.message);
          return;
        }
        // Give the decoder its own startup window, not the remainder of the
        // engine/session/playlist budget. Keep the original session URL.
        _startupTimer?.cancel();
        _startupTimer=Timer(const Duration(seconds:45),_fail);
      }catch(_){
        _fail('Could not verify the local HLS playlist.');
        return;
      }
    }else if (widget.demo == DesktopLiveDemo.peerHls) {
      try {
        final session = await LivePeerSession.start();
        if (!mounted || _error != null) { await session.close(); return; }
        setState(() => _session = session);
        url = session.playlist.toString();
      } catch (_) {
        if (!mounted || _error != null) return;
        setState(() => _transportNotice = 'Live engine unavailable. Playing direct HTTP.');
      }
    }
    if (!mounted || _error != null) return;
    _playbackStage='Opening media stream';
    _progress.reset();
    _mediaRequested=true;
    try { await _player.open(Media(url)); }
    on TimeoutException { _fail('The media player timed out opening the stream.'); }
    catch (error) { _fail(describeLiveMediaError(error.toString())); }
  }

  Future<void> _poll() async {
    if (!mounted || _polling) return;
    final session = _session;
    if (session == null) { setState(() {}); return; }
    _polling = true;
    try {
      final current = await session.stats();
      if (!mounted) return;
      final now = DateTime.now(), old = _traffic, last = _lastSample;
      final seconds = last == null ? 0.0 : now.difference(last).inMilliseconds / 1000;
      setState(() {
        _downloadRate = old == null || seconds <= 0 ? null :
          (current.origin + current.peer - old.origin - old.peer) / seconds;
        _uploadRate = old == null || seconds <= 0 ? null : (current.upload - old.upload) / seconds;
        _traffic = current; _lastSample = now;
      });
    } catch (_) {
      if (mounted) setState(() {
        _traffic = null; _lastSample = null; _downloadRate = null; _uploadRate = null;
      });
    } finally { _polling = false; }
  }

  void _fail([String? message]) {
    if (!mounted || _error != null || _choosing || _recovering) return;
    _startupTimer?.cancel();
    final detail=message??(_mediaRequested?'No advancing playback position before the startup timeout.':'Playback startup timed out.');
    _mediaRequested=false;
    debugPrint('Live playback: $_playbackStage — $detail');
    setState(() {
      _opening = false;
      _error = detail;
    });
    _stopTask=_stop();
    unawaited(_stopTask!);
  }

  Future<void> _backToSearch()async{
    if(_recovering||widget.event==null)return;
    setState(()=>_recovering=true);
    // Wait for the previous attempt to settle before letting another one start.
    // The old session is stopped even if it arrives after a startup timeout.
    try{await _openTask;}catch(_){}
    try{await _stopTask;}catch(_){}
    if(!mounted)return;
    setState((){
      _eventFeed=null;
      _readinessDetail=null;
      _activeAceHash=null;
      _activeAceTitle=null;
      _started=false;
      _mediaRequested=false;
      _progress.reset();
      _opening=false;
      _waitingP2p=false;
      _hasDiscovery=true;
      _choosing=true;
      _recovering=false;
      _error=null;
    });
  }

  Future<void> _stop() async {
    try { await _player.stop(); } catch (_) {}
    await _closeAce();
  }

  Future<void> _closeAce()async{
    final client=_aceClient,session=_aceSession;
    _aceClient=null;
    _aceSession=null;
    if(client==null)return;
    try{if(session!=null)await client.stop(session.command);}catch(_){}
    finally{client.close();}
  }

  @override
  void dispose() {
    _startupTimer?.cancel(); _pollTimer?.cancel();
    unawaited(_disposePlayer());
    super.dispose();
  }

  Future<void> _disposePlayer() async {
    await _errors?.cancel();
    await _position?.cancel();
    try { await _player.dispose().timeout(const Duration(seconds: 5)); } catch (_) {}
    await _session?.close();
    await _closeAce();
  }

  String _mib(int? bytes) => bytes == null ? '—' : '${(bytes / 1048576).toStringAsFixed(2)} MiB';
  String _rate(double? rate) => rate == null || rate < 0 ? '—' : '${(rate / 1024).toStringAsFixed(1)} KiB/s';

  Widget _diagnostics() {
    if(_activeAceHash!=null)return const Padding(padding:EdgeInsets.all(12),child:Text('Ace Stream network · engine-managed P2P session'));
    final stats = _traffic;
    final buffer = _player.state.buffer - _player.state.position;
    final bufferText = !_started || buffer.isNegative ? '—' : '${(buffer.inMilliseconds / 1000).toStringAsFixed(1)} s';
    final share = stats?.peerShare;
    return Container(
      color: DesktopStyle.panel,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (_transportNotice != null) Text(_transportNotice!),
        Wrap(spacing: 20, runSpacing: 8, children: [
          Text('Peers: ${stats?.peers ?? '—'}'),
          Text('HTTP: ${_mib(stats?.origin)}'),
          Text('P2P: ${_mib(stats?.peer)}'),
          Text('P2P share: ${share == null ? '—' : '${share.toStringAsFixed(1)}%'}'),
          Text('Upload: ${_mib(stats?.upload)}'),
          Text('Cache hits: ${_mib(stats?.cache)}'),
          Text('Down: ${_rate(_downloadRate)}'),
          Text('Up: ${_rate(_uploadRate)}'),
          Text('Demux buffer (est.): $bufferText'),
          const Text('Live latency: not measured'),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.event!=null&&_eventFeed==null&&_activeAceTitle!=null?_activeAceTitle!:
      widget.event?.title??(_activeAceHash!=null?'${_activeAceTitle??'Live broadcast'} — Ace Stream':'${widget.authorizedManifest==null?'Test channel':'Authorized stream'} — ${widget.demo.label}')), actions: [
      if(widget.event!=null&&_activeAceTitle!=null)Padding(padding:const EdgeInsets.symmetric(horizontal:12),
        child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:220),child:Text(_eventFeed==null?'Event coverage unconfirmed':_activeAceTitle!,overflow:TextOverflow.ellipsis)))),
      if(widget.event==null)Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(child: Text(_activeAceHash!=null?'Ace Stream P2P':_session == null ? 'Direct HTTP' : 'Peer lab / HTTP fallback'))),
    ]),
    body: Column(children: [
      Expanded(child: Stack(fit: StackFit.expand, children: [
        Video(controller: _controller,
          wakelock: DesktopPlaybackPreferences.awake(widget.prefs),
          subtitleViewConfiguration: DesktopPlaybackPreferences.subtitles(widget.prefs)),
        if (_opening && !_started) Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
          const CircularProgressIndicator(),
          const SizedBox(height:16),
          Text(_playbackStage,textAlign:TextAlign.center),
          if(_readinessDetail!=null)Padding(padding:const EdgeInsets.all(12),
            child:Text(_readinessDetail!,textAlign:TextAlign.center,style:const TextStyle(color:DesktopStyle.muted,fontSize:12))),
        ])),
        if(_waitingP2p)Material(color:Colors.black,child:Center(child:ConstrainedBox(
          constraints:const BoxConstraints(maxWidth:460),
          child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
            const LiveP2pNotice(),
            const SizedBox(height:12),
            FilledButton.icon(onPressed:()=>unawaited(_enableMappedP2p()),
              icon:const Icon(Icons.play_arrow),label:const Text('Play & enable P2P')),
          ])),
        ))),
        if(_hasDiscovery&&widget.event!=null)Offstage(offstage:!_choosing,child:TickerMode(enabled:_choosing,
          child:ExcludeFocus(excluding:!_choosing,child:EventBroadcastPanel(event:widget.event!,prefs:widget.prefs,onSelected:_selectEventBroadcast,
            broadcasterLabels:_broadcasterLabels)))),
        if (_error != null) Material(color:Colors.black,child:Center(child: Card(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_activeAceTitle??widget.event?.title??'Live playback',textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w600)),
            const SizedBox(height:8),
            Text(_error!, textAlign: TextAlign.center),
            Text('Stage: $_playbackStage',style:const TextStyle(color:DesktopStyle.muted,fontSize:12)),
            if(_readinessDetail!=null)Text(_readinessDetail!,textAlign:TextAlign.center,style:const TextStyle(color:DesktopStyle.muted,fontSize:12)),
            const SizedBox(height: 12),
            if(widget.event!=null)FilledButton(onPressed:_recovering?null:()=>unawaited(_backToSearch()),child:Text(_recovering?'Closing previous session…':'Back to search')),
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to Livestream')),
          ]),
        )))),
      ])),
      if(widget.event==null)_diagnostics(),
    ]),
  );
}

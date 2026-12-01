import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'ace_runtime.dart';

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
    final result=await showDialog<AceLiveResult>(context:context,builder:(_)=>const AceSearchDialog());
    if(context.mounted&&result!=null)onAcePlay?.call(result);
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
        if(onAuthorizedStream!=null) FilledButton.icon(onPressed:() async {
          final result=await showDialog<({DesktopLiveDemo engine,Uri uri})>(context:context,builder:(_)=>const _AuthorizedStreamDialog());
          if(result!=null&&context.mounted)onAuthorizedStream!(result.engine,result.uri);
        },icon:const Icon(Icons.link),label:const Text('Open authorized HLS / DASH stream')),
        const SizedBox(height:24),
        const Divider(),
        const SizedBox(height:16),
        const Text('Playback engine tests',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
        const SizedBox(height:12),
        const Wrap(spacing: 8, runSpacing: 8, children: [
          DesktopTag('Experimental', highlighted: true),
          DesktopTag('Direct HTTP fallback'),
          DesktopTag('Manual WebRTC pairing'),
        ]),
        const SizedBox(height: 24),
        const Text('Unified Streaming test channel',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        const Text('This is not a sports broadcast. Use direct playback or pair two trusted devices for the HLS transport experiment.'),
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
        const Text('Peer mode uses the bundled live engine. No public tracker, relay or automatic discovery. Only pair with a trusted test session; pairing codes can contain local network addresses.',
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

class _AuthorizedStreamDialog extends StatefulWidget{
  const _AuthorizedStreamDialog();
  @override State<_AuthorizedStreamDialog> createState()=>_AuthorizedStreamDialogState();
}
class _AuthorizedStreamDialogState extends State<_AuthorizedStreamDialog>{
  final _input=TextEditingController();
  DesktopLiveDemo _engine=DesktopLiveDemo.hls;
  bool _authorized=false;
  String? _error;
  @override void dispose(){_input.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Open authorized stream'),
    content:SizedBox(width:480,child:SingleChildScrollView(child:Column(
      mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Enter a direct HTTPS manifest provided for native playback. Custom streams use direct HTTP only; peer sharing is not enabled.'),
        DropdownButton<DesktopLiveDemo>(value:_engine,items:[
          for(final engine in [DesktopLiveDemo.hls,DesktopLiveDemo.dash])
            DropdownMenuItem(value:engine,child:Text(engine.label)),
        ],onChanged:(value){if(value!=null)setState(()=>_engine=value);}),
        TextField(controller:_input,decoration:InputDecoration(labelText:'HTTPS manifest URL',errorText:_error)),
        CheckboxListTile(value:_authorized,onChanged:(value)=>setState(()=>_authorized=value??false),
          title:const Text('I have permission to play this feed.'),controlAffinity:ListTileControlAffinity.leading),
      ],
    ))),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:!_authorized?null:(){
        final uri=parseAuthorizedLiveManifest(_input.text,_engine);
        if(uri==null){setState(()=>_error='Enter a valid HTTPS manifest for this engine.');return;}
        Navigator.pop(context,(engine:_engine,uri:uri));
      },child:const Text('Play')),
    ],
  );
}

class DesktopLivePlayer extends StatefulWidget {
  const DesktopLivePlayer({super.key, required this.demo, required this.prefs,this.authorizedManifest,this.aceInfohash,this.aceTitle}) : assert(authorizedManifest==null||demo!=DesktopLiveDemo.peerHls),assert(aceInfohash==null||(authorizedManifest==null&&demo==DesktopLiveDemo.hls));
  final String? aceInfohash,aceTitle;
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
  StreamSubscription<bool>? _playing;
  Timer? _startupTimer, _pollTimer;
  LivePeerSession? _session;
  AceLiveClient? _aceClient;
  AceLiveSession? _aceSession;
  LiveTraffic? _traffic;
  DateTime? _lastSample;
  double? _downloadRate, _uploadRate;
  bool _polling = false, _opening = true, _started = false;
  String? _error, _transportNotice;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player);
    _errors = _player.stream.error.listen((_) => _fail());
    _playing = _player.stream.playing.listen((playing) {
      if (!mounted || !playing || _error != null || _started) return;
      _startupTimer?.cancel();
      setState(() { _started = true; _opening = false; });
    });
    _startupTimer = Timer(const Duration(seconds: 45), _fail);
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_poll()));
    unawaited(_open());
  }

  Future<void> _open() async {
    var url = widget.authorizedManifest?.toString() ?? widget.demo.url;
    if(widget.aceInfohash!=null){
      final client=AceLiveClient();
      try{
        if(await AceRuntime.ensureReady()!=AceRuntimeStatus.ready){throw StateError('Ace Stream engine unavailable');}
        if(!mounted||_error!=null){client.close();return;}
        final session=await client.start(widget.aceInfohash!);
        if(!mounted||_error!=null){
          try{await client.stop(session.command);}finally{client.close();}
          return;
        }
        _aceClient=client;
        _aceSession=session;
        url=session.playback.toString();
      }catch(_){
        client.close();
        _fail();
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
    try { await _player.open(Media(url)); } catch (_) { _fail(); }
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

  void _fail() {
    if (!mounted || _error != null) return;
    _startupTimer?.cancel();
    setState(() {
      _opening = false;
      _error = widget.aceInfohash!=null?'Could not start this broadcast. Check the local Ace Stream engine and source availability.':widget.authorizedManifest==null?'Could not play this test channel. Return to Livestream and try direct HLS.':'Could not play this source. Return to Livestream and select another source.';
    });
    unawaited(_stop());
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
    await _playing?.cancel();
    try { await _player.dispose().timeout(const Duration(seconds: 5)); } catch (_) {}
    await _session?.close();
    await _closeAce();
  }

  String _mib(int? bytes) => bytes == null ? '—' : '${(bytes / 1048576).toStringAsFixed(2)} MiB';
  String _rate(double? rate) => rate == null || rate < 0 ? '—' : '${(rate / 1024).toStringAsFixed(1)} KiB/s';

  Widget _diagnostics() {
    if(widget.aceInfohash!=null)return const Padding(padding:EdgeInsets.all(12),child:Text('Ace Stream network · engine-managed P2P session'));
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
    appBar: AppBar(title: Text(widget.aceInfohash!=null?'${widget.aceTitle??'Live broadcast'} — Ace Stream':'${widget.authorizedManifest==null?'Test channel':'Authorized stream'} — ${widget.demo.label}'), actions: [
      if (_session != null) TextButton.icon(
        onPressed: _error != null ? null : () => showDialog<void>(context: context,
          builder: (_) => _PairDialog(session: _session!)),
        icon: const Icon(Icons.link), label: const Text('Pair peer')),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(child: Text(widget.aceInfohash!=null?'Ace Stream P2P':_session == null ? 'Direct HTTP' : 'Peer lab / HTTP fallback'))),
    ]),
    body: Column(children: [
      Expanded(child: Stack(fit: StackFit.expand, children: [
        Video(controller: _controller,
          wakelock: DesktopPlaybackPreferences.awake(widget.prefs),
          subtitleViewConfiguration: DesktopPlaybackPreferences.subtitles(widget.prefs)),
        if (_opening && !_started) const Center(child: CircularProgressIndicator()),
        if (_error != null) Center(child: Card(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to Livestream')),
          ]),
        ))),
      ])),
      _diagnostics(),
    ]),
  );
}

class _PairDialog extends StatefulWidget {
  const _PairDialog({required this.session});
  final LivePeerSession session;
  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  final input = TextEditingController();
  String? output, message;
  bool busy = false;
  Future<void> run(String action) async {
    if (busy) return;
    setState(() { busy = true; message = null; output = null; });
    try {
      final response = await widget.session.signal(action,
        action == 'answer' || action == 'accept' ? input.text.trim() : null);
      if (!mounted) return;
      setState(() {
        output = response.isEmpty ? null : response;
        message = switch (action) {
          'offer' => 'Copy this offer to the other session.',
          'answer' => 'Copy this answer back to the first session.',
          'accept' => 'Answer accepted. Check connected peer count.',
          _ => 'Peer disconnected.',
        };
      });
    } catch (_) {
      if (mounted) setState(() => message = 'Pairing failed. Check the code and retry.');
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  void dispose() { input.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Pair trusted test sessions'),
    content: SizedBox(width: 540, child: SingleChildScrollView(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        const Text('1. Session A creates an offer. 2. Session B pastes the offer and creates an answer. 3. Session A pastes the answer and accepts it. Codes may contain local IP addresses. Only share with a trusted peer.'),
        const SizedBox(height: 12),
        TextField(controller: input, enabled: !busy, maxLines: 3,
          decoration: const InputDecoration(labelText: 'Paste offer or answer')),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(onPressed: busy ? null : () => run('offer'), child: const Text('Create offer')),
          OutlinedButton(onPressed: busy ? null : () => run('answer'), child: const Text('Create answer')),
          OutlinedButton(onPressed: busy ? null : () => run('accept'), child: const Text('Accept answer')),
          OutlinedButton(onPressed: busy ? null : () => run('disconnect'), child: const Text('Disconnect')),
        ]),
        if (busy) const LinearProgressIndicator(),
        if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(message!)),
        if (output != null) ...[
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: output!)),
            icon: const Icon(Icons.copy), label: const Text('Copy pairing code')),
        ],
      ],
    ))),
    actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
  );
}

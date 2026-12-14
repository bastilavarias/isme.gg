import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

const _channel = MethodChannel('gg.isme/music_addon');
final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
const musicLocalOrigin = 'https://music.isme.invalid/';

class MusicAction {
  final String action, value;
  const MusicAction._(this.action, this.value);
  static MusicAction parse(String raw) {
    if (raw.length > 2048) throw const FormatException('Invalid music request');
    final data = jsonDecode(raw);
    if (data is! Map || data['action'] is! String || data['value'] is! String) {
      throw const FormatException('Invalid music request');
    }
    final action = data['action'] as String, value = (data['value'] as String).trim();
    if (action == 'browse' && value.isEmpty ||
        action == 'search' && value.isNotEmpty && value.length <= 160 ||
        action == 'play' && _videoId.hasMatch(value)) {
      return MusicAction._(action, value);
    }
    throw const FormatException('Unsupported music request');
  }
}

Future<void> openMusicDestination(String action, String value) =>
    _channel.invokeMethod<void>('open', {'action': action, 'value': value});

/// A provider-only WebView; never expose the add-on bridge to YouTube.
class YouTubeMusicPlayer extends StatefulWidget {
  final String id;
  const YouTubeMusicPlayer({super.key, required this.id});
  @override State<YouTubeMusicPlayer> createState() => _YouTubeMusicPlayerState();
}

class _YouTubeMusicPlayerState extends State<YouTubeMusicPlayer> with WidgetsBindingObserver {
  WebViewController? controller;
  bool loading = true, unavailable = false;
  int generation = 0;
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
  }
  Future<void> load() async {
    final attempt = ++generation;
    setState(() { loading = true; unavailable = false; controller = null; });
    try {
      if (!_videoId.hasMatch(widget.id)) throw const FormatException('Invalid video');
      final appId = await _channel.invokeMethod<String>('appId');
      if (appId == null || !RegExp(r'^[a-zA-Z0-9_.]+$').hasMatch(appId)) {
        throw StateError('Application identity unavailable');
      }
      final c = WebViewController();
      await c.setJavaScriptMode(JavaScriptMode.unrestricted);
      await c.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          if (!request.isMainFrame || request.url == 'about:blank') return NavigationDecision.navigate;
          final uri = Uri.tryParse(request.url);
          if (uri != null && uri.scheme == 'https' &&
              const ['www.youtube.com','youtube.com','m.youtube.com','music.youtube.com'].contains(uri.host) &&
              uri.userInfo.isEmpty && !uri.hasPort) return NavigationDecision.navigate;
          return NavigationDecision.prevent;
        },
        onWebResourceError: (error) {
          if (mounted && attempt == generation && error.isForMainFrame == true) {
            setState(() { unavailable = true; loading = false; controller = null; });
          }
        },
      ));
      if (!mounted || attempt != generation) return;
      setState(() {controller = c; loading = false;});
      await c.loadRequest(Uri.https('www.youtube.com','/embed/${widget.id}', {'playsinline':'1'}),
        headers: {'Referer':'https://${appId.toLowerCase()}/'});
    } catch (_) {
      if (mounted && attempt == generation) {
        setState(() { unavailable = true; loading = false; controller = null; });
      }
    }
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // Do not continue provider playback on a hidden/background surface.
      generation++;
      final old = controller;
      if (old != null) unawaited(old.loadRequest(Uri.parse('about:blank')).catchError((Object _){}));
      if (mounted) setState(() {controller = null; loading = false;});
    }
  }
  Future<void> external() async {
    try {await openMusicDestination('watch',widget.id);}
    catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Could not open YouTube Music.')));
    }
  }
  @override void dispose() {
    generation++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('YouTube player')),
    body: SafeArea(child:Column(children:[
      Expanded(child: controller != null ? WebViewWidget(controller:controller!) :
        Center(child:loading ? const CircularProgressIndicator() : Column(
          mainAxisSize:MainAxisSize.min, children:[
            Text(unavailable ? 'Player unavailable' : 'Playback stopped'),
            const SizedBox(height:12),
            OutlinedButton(onPressed:load,child:const Text('Load player')),
          ]))),
      Padding(padding:const EdgeInsets.all(12),child:Column(children:[
        const Text('Playback provided by YouTube. Availability and ads are controlled by YouTube.',textAlign:TextAlign.center),
        TextButton(onPressed:external,child:const Text('Open in YouTube Music')),
      ])),
    ])),
  );
}

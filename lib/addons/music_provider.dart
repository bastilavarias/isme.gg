import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

const _channel = MethodChannel('gg.isme/music_addon');
final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
const musicLocalOrigin = 'https://music.isme.invalid/';
const _providerHosts = ['music.youtube.com','www.youtube.com','youtube.com','m.youtube.com'];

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

  Uri get destination => switch(action) {
    'browse' => Uri.https('music.youtube.com','/'),
    'search' => Uri.https('music.youtube.com','/search',{'q':value}),
    'play' => Uri.https('www.youtube.com','/embed/$value',{'playsinline':'1'}),
    _ => throw StateError('Invalid music request'),
  };
}

bool allowedMusicNavigation(String url) {
  if (url == 'about:blank') return true;
  final uri = Uri.tryParse(url);
  return uri != null && uri.scheme == 'https' && _providerHosts.contains(uri.host) &&
      uri.userInfo.isEmpty && !uri.hasPort;
}

/// Provider-only WebView: all browse, search and player navigation stays inside
/// isme.gg. No add-on JavaScript channels, DOM injection or external intents.
class YouTubeMusicPlayer extends StatefulWidget {
  final MusicAction request;
  const YouTubeMusicPlayer({super.key, required this.request});
  @override State<YouTubeMusicPlayer> createState() => _YouTubeMusicPlayerState();
}

class _YouTubeMusicPlayerState extends State<YouTubeMusicPlayer> with WidgetsBindingObserver {
  WebViewController? controller;
  bool loading = true, unavailable = false, blocked = false, backAvailable = false;
  int generation = 0;
  Uri? lastPage;
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
  }
  Future<void> load({Uri? destination}) async {
    final attempt = ++generation;
    final target = destination ?? lastPage ?? widget.request.destination;
    final previous = controller;
    setState(() { loading = true; unavailable = false; blocked = false; backAvailable = false; controller = null; });
    if (previous != null) unawaited(previous.loadRequest(Uri.parse('about:blank')).catchError((Object _){}));
    try {
      if (!allowedMusicNavigation(target.toString()) || target.scheme != 'https') {
        throw const FormatException('Invalid provider destination');
      }
      final c = WebViewController();
      await c.setJavaScriptMode(JavaScriptMode.unrestricted);
      await c.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          if (!request.isMainFrame) return NavigationDecision.navigate;
          if (allowedMusicNavigation(request.url)) return NavigationDecision.navigate;
          if (mounted && attempt == generation) setState(() => blocked = true);
          return NavigationDecision.prevent;
        },
        onPageStarted: (url) {
          if (mounted && attempt == generation && url != 'about:blank') {
            setState(() { loading = true; blocked = false; });
          }
        },
        onPageFinished: (url) async {
          if (!mounted || attempt != generation || url == 'about:blank') return;
          if (allowedMusicNavigation(url)) lastPage = Uri.tryParse(url);
          bool canBack = false;
          try {canBack = await c.canGoBack();} catch (_) {}
          if (mounted && attempt == generation) setState(() {
            loading = false; backAvailable = canBack;
          });
        },
        onWebResourceError: (error) {
          if (mounted && attempt == generation && error.isForMainFrame == true) {
            setState(() { unavailable = true; loading = false; controller = null; });
          }
        },
      ));
      final headers = <String,String>{};
      if (target.host == 'www.youtube.com' && target.path.startsWith('/embed/')) {
        final appId = await _channel.invokeMethod<String>('appId');
        if (appId == null || !RegExp(r'^[a-zA-Z0-9_.]+$').hasMatch(appId)) {
          throw StateError('Application identity unavailable');
        }
        headers['Referer'] = 'https://${appId.toLowerCase()}/';
      }
      if (!mounted || attempt != generation) return;
      setState(() => controller = c);
      await c.loadRequest(target,headers:headers);
    } catch (_) {
      if (mounted && attempt == generation) {
        setState(() { unavailable = true; loading = false; controller = null; });
      }
    }
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      generation++;
      final old = controller;
      if (old != null) unawaited(old.loadRequest(Uri.parse('about:blank')).catchError((Object _){}));
      if (mounted) setState(() {controller = null; loading = false; backAvailable = false;});
    }
  }
  Future<void> goBack() async {
    final c = controller;
    if (c == null) return;
    try {if(await c.canGoBack()) await c.goBack();} catch (_) {}
  }
  void youtubeSearch() {
    final request = widget.request;
    final uri = request.action == 'search'
        ? Uri.https('m.youtube.com','/results',{'search_query':request.value})
        : request.action == 'play'
            ? Uri.https('m.youtube.com','/watch',{'v':request.value})
            : Uri.https('m.youtube.com','/',{});
    unawaited(load(destination:uri));
  }
  @override void dispose() {
    generation++;
    WidgetsBinding.instance.removeObserver(this);
    final old = controller;
    if(old != null) unawaited(old.loadRequest(Uri.parse('about:blank')).catchError((Object _){}));
    super.dispose();
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.request.action == 'play' ? 'YouTube player' : 'YouTube Music'),
      actions:[
        if(backAvailable) IconButton(tooltip:'Previous page',onPressed:goBack,icon:const Icon(Icons.arrow_back_ios_new)),
        IconButton(tooltip:'Reload provider',onPressed:()=>unawaited(load()),icon:const Icon(Icons.refresh)),
        PopupMenuButton<String>(
          onSelected:(_)=>youtubeSearch(),
          itemBuilder:(_)=>const [PopupMenuItem(value:'youtube',child:Text('Use YouTube in app'))],
        ),
      ],
    ),
    body: SafeArea(child:Column(children:[
      if(loading && controller!=null) const LinearProgressIndicator(),
      if(blocked) const Padding(padding:EdgeInsets.all(10),child:Text('External navigation blocked. You are still inside isme.gg.')),
      Expanded(child: controller != null ? WebViewWidget(controller:controller!) :
        Center(child:loading ? const CircularProgressIndicator() : Padding(
          padding:const EdgeInsets.all(20),child:Column(
          mainAxisSize:MainAxisSize.min, children:[
            Text(unavailable ? 'Provider page unavailable' : 'Playback stopped'),
            const SizedBox(height:12),
            OutlinedButton(onPressed:()=>unawaited(load()),child:const Text('Reload')),
            TextButton(onPressed:youtubeSearch,child:const Text('Use YouTube in app')),
          ])))),
      const Padding(padding:EdgeInsets.all(10),child:Text(
        'Provided by YouTube. Availability and ads are controlled by YouTube.',textAlign:TextAlign.center)),
    ])),
  );
}

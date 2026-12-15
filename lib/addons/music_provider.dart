import 'dart:convert';
import 'package:flutter/services.dart';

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

/// Rules come only from the verified local add-on package, never provider JS.
String? musicFilterRules(String html) {
  final match = RegExp(r'<script type="application/json" id="isme-filter-rules">([\s\S]*?)</script>').firstMatch(html);
  if (match == null) return null;
  final raw = match.group(1)!;
  if (raw.length > 16384) return null;
  try {
    final rules = jsonDecode(raw);
    if (rules is! List || rules.length > 256 || rules.any((r) => r is! String ||
        !RegExp(r'^(?:@@)?\|\|[a-z0-9](?:[a-z0-9.-]{0,251}[a-z0-9])?\^$').hasMatch(r))) return null;
    final value = rules.cast<String>().join('\n');
    return value.length <= 16384 ? value : null;
  } catch (_) { return null; }
}

/// Launches a non-exported Activity in the same app, not a browser Intent.
Future<String?> openNativeMusic(MusicAction request, String html) {
  final fallback = switch (request.action) {
    'search' => Uri.https('m.youtube.com', '/results', {'search_query': request.value}),
    'play' => Uri.https('m.youtube.com', '/watch', {'v': request.value}),
    _ => Uri.https('m.youtube.com', '/'),
  };
  return _channel.invokeMethod<String>('openBrowser', {
    'destination': request.destination.toString(),
    'fallback': fallback.toString(),
    'rules': musicFilterRules(html),
  });
}

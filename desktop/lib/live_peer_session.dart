import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class LiveTraffic {
  const LiveTraffic({required this.peers, required this.origin, required this.peer,
    required this.upload, required this.cache});
  factory LiveTraffic.fromJson(Map<String, dynamic> json) => LiveTraffic(
    peers: json['peers'] as int, origin: json['originBytes'] as int,
    peer: json['peerBytes'] as int, upload: json['uploadBytes'] as int,
    cache: json['cacheBytes'] as int);
  final int peers, origin, peer, upload, cache;
  double? get peerShare => origin + peer == 0 ? null : 100 * peer / (origin + peer);
}

/// Optional, experimental child process. Never runs on direct playback routes.
class LivePeerSession {
  LivePeerSession._(this._process, this.base, this._stdout, this._stderr);
  final Process _process;
  final Uri base;
  final StreamSubscription<String> _stdout, _stderr;
  final http.Client _http = http.Client();
  bool _closed = false;
  Uri get playlist => base.resolve('scte35-audio_eng=128000-video=1000000.m3u8');

  static String? get executable {
    final name = Platform.isWindows ? 'isme-live-engine.exe' : 'isme-live-engine';
    final bundled = File('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}$name');
    final configured = Platform.environment['ISME_LIVE_ENGINE'];
    if (configured != null && File(configured).existsSync()) return File(configured).absolute.path;
    if (bundled.existsSync()) return bundled.path;
    return null;
  }

  static Future<LivePeerSession> start() async {
    final path = executable;
    if (path == null) throw StateError('Live engine missing');
    final process = await Process.start(path, []);
    final ready = Completer<Uri>();
    final stdout = process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      if (ready.isCompleted) return;
      try {
        final base = Uri.parse((jsonDecode(line) as Map)['base'] as String);
        if (base.scheme != 'http' || base.host != '127.0.0.1' ||
            !base.hasPort || !RegExp(r'^/[a-f0-9]{64}/$').hasMatch(base.path) ||
            base.hasQuery || base.hasFragment || base.userInfo.isNotEmpty) {
          throw const FormatException('Invalid local endpoint');
        }
        ready.complete(base);
      } catch (_) { ready.completeError(StateError('Invalid live engine handshake')); }
    });
    final stderr = process.stderr.transform(utf8.decoder).listen((_) {});
    unawaited(process.exitCode.then((_) {
      if (!ready.isCompleted) ready.completeError(StateError('Live engine exited'));
    }));
    try {
      final base = await ready.future.timeout(const Duration(seconds: 8));
      return LivePeerSession._(process, base, stdout, stderr);
    } catch (_) {
      process.kill();
      unawaited(stdout.cancel());
      unawaited(stderr.cancel());
      rethrow;
    }
  }

  Future<LiveTraffic> stats() async {
    final res = await _http.get(base.resolve('stats')).timeout(const Duration(seconds: 3));
    if (res.statusCode != 200) throw StateError('Diagnostics unavailable');
    return LiveTraffic.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<String> signal(String action, [String? description]) async {
    if (!const ['offer','answer','accept','disconnect'].contains(action)) {
      throw ArgumentError('Unknown pairing action');
    }
    final res = await _http.post(base.resolve(action),
      headers: const {'Content-Type': 'application/json'}, body: description)
      .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200 && res.statusCode != 204) throw StateError('Pairing failed');
    return res.body;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _http.close();
    _process.kill();
    unawaited(_stdout.cancel());
    unawaited(_stderr.cancel());
    try { await _process.exitCode.timeout(const Duration(seconds: 3)); } catch (_) {}
  }
}

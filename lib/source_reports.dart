import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Fire-and-forget anonymous bad-source reporting for crowd demotion.
/// Sends only `{ imdbId, infoHash, reason }` with zero user identity and fails open.
class SourceReports {
  static const _configuredEndpoint = String.fromEnvironment('ISME_SOURCE_REPORTS_URL');
  static const _defaultHost = 'isme-sources.techisnotconstant.shop';
  static const _defaultPath = '/v1/source-reports';

  static String get defaultEndpoint => _configuredEndpoint.isNotEmpty
      ? _configuredEndpoint
      : Uri(scheme: 'https', host: _defaultHost, path: _defaultPath).toString();

  static const Set<String> allowedReasons = {
    'wrong_audio',
    'cam',
    'out_of_sync',
    'broken',
    'other',
  };

  static final _reImdb = RegExp(r'^tt[0-9]{7,10}$');
  static final _reHash = RegExp(r'^[a-f0-9]{40}$');

  static String? extractImdbId({Object? stateImdbId, String? mediaId}) {
    for (final raw in [stateImdbId?.toString(), mediaId]) {
      if (raw == null) continue;
      var value = raw.trim();
      if (value.isEmpty) continue;
      if (value.startsWith('imdb:')) value = value.substring(5);
      final colon = value.indexOf(':');
      if (colon > 0) value = value.substring(0, colon);
      value = value.trim();
      if (_reImdb.hasMatch(value)) return value;
    }
    return null;
  }

  static String? extractInfoHash(String? downloadKey) {
    if (downloadKey == null || downloadKey.isEmpty) return null;
    final hash = downloadKey.split(':').first.trim().toLowerCase();
    return _reHash.hasMatch(hash) ? hash : null;
  }

  static Future<bool> report({
    required String? imdbId,
    required String? infoHash,
    String reason = 'other',
    String? endpoint,
    bool allowLocalHttp = false,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final target = (endpoint ?? defaultEndpoint).trim();
    final cleanImdb = extractImdbId(stateImdbId: imdbId);
    final cleanHash = extractInfoHash(infoHash);
    final cleanReason = allowedReasons.contains(reason) ? reason : 'other';
    if (cleanImdb == null || cleanHash == null || target.isEmpty) {
      return false;
    }
    final uri = Uri.tryParse(target);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
    final isLoopback = uri.host == '127.0.0.1' || uri.host.toLowerCase() == 'localhost';
    if (uri.scheme != 'https' && !(allowLocalHttp && uri.scheme == 'http' && isLoopback)) {
      return false;
    }

    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.postUrl(uri).timeout(timeout);
      req.followRedirects = false;
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      req.headers.set(HttpHeaders.userAgentHeader, 'isme-client/1.0');
      req.write(jsonEncode({
        'imdbId': cleanImdb,
        'infoHash': cleanHash,
        'reason': cleanReason,
      }));
      final resp = await req.close().timeout(timeout);
      await resp.drain<void>().timeout(timeout);
      return resp.statusCode == HttpStatus.accepted || resp.statusCode == HttpStatus.ok;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static void reportInBackground({
    required Object? stateImdbId,
    required String? mediaId,
    required String? downloadKey,
    String reason = 'other',
    String? endpoint,
  }) {
    final imdbId = extractImdbId(stateImdbId: stateImdbId, mediaId: mediaId);
    final infoHash = extractInfoHash(downloadKey);
    if (imdbId == null || infoHash == null) return;
    unawaited(report(
      imdbId: imdbId,
      infoHash: infoHash,
      reason: reason,
      endpoint: endpoint,
    ));
  }
}

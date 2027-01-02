import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'app_preferences.dart';
import 'catalog_region.dart';
import 'local_profile.dart';
import 'profile_store.dart';

/// Account-free, LAN-only profile & library transfer between Phone, Android TV,
/// and Windows Desktop. Never sends data to an external server; transfers only
/// portable profile identity, region, watch history, My List, and playback prefs.
class LibrarySyncSnapshot {
  static const int schemaVersion = 1;
  static const int maxPayloadBytes = 512 * 1024;

  static const Set<String> portableStringKeys = {
    CatalogRegion.preferenceKey,
    'watch-v1',
    'bookmarks-v1',
    AppPreferences.subtitleLanguageKey,
    AppPreferences.audioLanguageKey,
    'desktop.subtitleLanguage',
  };
  static const Set<String> portableBoolKeys = {
    AppPreferences.autoplayKey,
    'desktop.autoplayNext',
  };
  static const Set<String> portableIntKeys = {
    AppPreferences.subtitleSizeKey,
    'desktop.subtitleSize',
  };
  static const Set<String> portableStringListKeys = {
    'isme-mobile-searches',
  };

  final int schema;
  final String exportedAt;
  final List<SyncedProfile> profiles;

  const LibrarySyncSnapshot({
    required this.schema,
    required this.exportedAt,
    required this.profiles,
  });

  Map<String, dynamic> toJson() => {
        'schema': schema,
        'exportedAt': exportedAt,
        'profiles': [for (final p in profiles) p.toJson()],
      };

  String encode() => jsonEncode(toJson());

  static LibrarySyncSnapshot exportFrom(ProfileStore store, {DateTime? now}) {
    final rows = store.profiles;
    final exported = <SyncedProfile>[];
    for (final profile in rows) {
      final scoped = ProfilePreferences(store, profile.id);
      final strings = <String, String>{};
      for (final key in portableStringKeys) {
        final v = scoped.getString(key);
        if (v != null) strings[key] = v;
      }
      final bools = <String, bool>{};
      for (final key in portableBoolKeys) {
        final v = scoped.getBool(key);
        if (v != null) bools[key] = v;
      }
      final ints = <String, int>{};
      for (final key in portableIntKeys) {
        final v = scoped.getInt(key);
        if (v != null) ints[key] = v;
      }
      final stringLists = <String, List<String>>{};
      for (final key in portableStringListKeys) {
        final v = scoped.getStringList(key);
        if (v != null) stringLists[key] = v;
      }
      exported.add(SyncedProfile(
        profile: profile,
        strings: strings,
        bools: bools,
        ints: ints,
        stringLists: stringLists,
      ));
    }
    return LibrarySyncSnapshot(
      schema: schemaVersion,
      exportedAt: (now ?? DateTime.now().toUtc()).toIso8601String(),
      profiles: exported,
    );
  }

  static LibrarySyncSnapshot decode(String raw) {
    if (utf8.encode(raw).length > maxPayloadBytes) {
      throw const FormatException('Sync payload exceeds 512 KiB limit');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) throw const FormatException('Invalid sync snapshot');
    if (decoded['schema'] != schemaVersion) {
      throw FormatException('Unsupported sync schema: ${decoded['schema']}');
    }
    final list = decoded['profiles'];
    if (list is! List || list.isEmpty || list.length > ProfileStore.limit) {
      throw const FormatException('Invalid profiles list in sync snapshot');
    }
    final profiles = <SyncedProfile>[];
    final seen = <String>{};
    for (final item in list) {
      if (item is! Map) throw const FormatException('Invalid profile entry');
      final sp = SyncedProfile.fromJson(Map<String, dynamic>.from(item));
      if (!seen.add(sp.profile.id)) {
        throw const FormatException('Duplicate profile ID in sync snapshot');
      }
      profiles.add(sp);
    }
    return LibrarySyncSnapshot(
      schema: schemaVersion,
      exportedAt: decoded['exportedAt']?.toString() ?? '',
      profiles: profiles,
    );
  }
}

class SyncedProfile {
  final LocalProfile profile;
  final Map<String, String> strings;
  final Map<String, bool> bools;
  final Map<String, int> ints;
  final Map<String, List<String>> stringLists;

  const SyncedProfile({
    required this.profile,
    required this.strings,
    required this.bools,
    required this.ints,
    required this.stringLists,
  });

  Map<String, dynamic> toJson() => {
        'id': profile.id,
        'name': profile.name,
        'avatar': profile.avatar,
        'strings': strings,
        'bools': bools,
        'ints': ints,
        'stringLists': stringLists,
      };

  static SyncedProfile fromJson(Map<String, dynamic> row) {
    final id = row['id'];
    final name = row['name'];
    final avatar = row['avatar'];
    if (id is! String ||
        !ProfileStore.validId(id) ||
        name is! String ||
        avatar is! String ||
        !LocalProfile.avatars.containsKey(avatar)) {
      throw const FormatException('Invalid synced profile identity');
    }
    final strings = <String, String>{};
    if (row['strings'] is Map) {
      for (final entry in (row['strings'] as Map).entries) {
        if (entry.key is String &&
            LibrarySyncSnapshot.portableStringKeys.contains(entry.key) &&
            entry.value is String) {
          final k = entry.key as String;
          final v = entry.value as String;
          if (k == CatalogRegion.preferenceKey && !CatalogRegion.supported(v)) continue;
          strings[k] = v;
        }
      }
    }
    final bools = <String, bool>{};
    if (row['bools'] is Map) {
      for (final entry in (row['bools'] as Map).entries) {
        if (entry.key is String &&
            LibrarySyncSnapshot.portableBoolKeys.contains(entry.key) &&
            entry.value is bool) {
          bools[entry.key as String] = entry.value as bool;
        }
      }
    }
    final ints = <String, int>{};
    if (row['ints'] is Map) {
      for (final entry in (row['ints'] as Map).entries) {
        if (entry.key is String &&
            LibrarySyncSnapshot.portableIntKeys.contains(entry.key) &&
            entry.value is int) {
          ints[entry.key as String] = entry.value as int;
        }
      }
    }
    final stringLists = <String, List<String>>{};
    if (row['stringLists'] is Map) {
      for (final entry in (row['stringLists'] as Map).entries) {
        if (entry.key is String &&
            LibrarySyncSnapshot.portableStringListKeys.contains(entry.key) &&
            entry.value is List) {
          stringLists[entry.key as String] =
              (entry.value as List).whereType<String>().take(30).toList();
        }
      }
    }
    return SyncedProfile(
      profile: LocalProfile(id: id, name: LocalProfile.cleanName(name), avatar: avatar),
      strings: strings,
      bools: bools,
      ints: ints,
      stringLists: stringLists,
    );
  }
}

class LibrarySyncResult {
  final int profilesImported;
  final int profilesSkipped;
  const LibrarySyncResult({required this.profilesImported, required this.profilesSkipped});
}

/// Applies an incoming snapshot onto a local ProfileStore without wiping existing
/// local watch history or My List items.
class LibrarySync {
  static Future<LibrarySyncResult> importSnapshot(
      ProfileStore store, LibrarySyncSnapshot snapshot) async {
    await store.initialize();
    final existing = store.profiles;
    final mergedRegistry = <LocalProfile>[...existing];
    var imported = 0;
    var skipped = 0;

    for (final incoming in snapshot.profiles) {
      final idx = mergedRegistry.indexWhere((p) => p.id == incoming.profile.id);
      if (idx >= 0) {
        mergedRegistry[idx] = incoming.profile;
      } else if (mergedRegistry.length < ProfileStore.limit) {
        mergedRegistry.add(incoming.profile);
      } else {
        skipped++;
        continue;
      }

      final scoped = ProfilePreferences(store, incoming.profile.id);
      for (final entry in incoming.strings.entries) {
        if (entry.key == 'watch-v1' || entry.key == 'bookmarks-v1') {
          final merged = _mergeIdJsonList(scoped.getString(entry.key), entry.value);
          await scoped.setString(entry.key, merged);
        } else {
          await scoped.setString(entry.key, entry.value);
        }
      }
      for (final entry in incoming.bools.entries) {
        await scoped.setBool(entry.key, entry.value);
      }
      for (final entry in incoming.ints.entries) {
        await scoped.setInt(entry.key, entry.value);
      }
      for (final entry in incoming.stringLists.entries) {
        final merged = <String>[
          ...entry.value,
          ...(scoped.getStringList(entry.key) ?? const <String>[]),
        ].toSet().take(30).toList();
        await scoped.setStringList(entry.key, merged);
      }
      imported++;
    }

    await store.prefs.setString(
      ProfileStore.registryKey,
      jsonEncode([
        for (final p in mergedRegistry) {'id': p.id, 'name': p.name, 'avatar': p.avatar}
      ]),
    );
    return LibrarySyncResult(profilesImported: imported, profilesSkipped: skipped);
  }

  /// Merges two JSON-encoded lists of `{id: ...}` records (bookmarks/watch history),
  /// keeping incoming updates first and preserving local-only items.
  static String _mergeIdJsonList(String? localRaw, String incomingRaw) {
    List<dynamic> decodeList(String? raw) {
      if (raw == null || raw.trim().isEmpty) return const [];
      try {
        final d = jsonDecode(raw);
        return d is List ? d : const [];
      } catch (_) {
        return const [];
      }
    }

    final incomingList = decodeList(incomingRaw);
    final localList = decodeList(localRaw);
    if (incomingList.isEmpty) return localRaw ?? '[]';
    if (localList.isEmpty) return incomingRaw;

    final merged = <dynamic>[];
    final seenIds = <String>{};
    for (final item in [...incomingList, ...localList]) {
      if (item is Map && item['id'] is String) {
        final id = item['id'] as String;
        if (seenIds.add(id)) merged.add(item);
      } else {
        merged.add(item);
      }
    }
    return jsonEncode(merged);
  }

  static bool isPrivateLanHost(String host) {
    final clean = host.trim().toLowerCase();
    if (clean == 'localhost' || clean == '127.0.0.1' || clean == '::1') return true;
    final parsed = InternetAddress.tryParse(clean);
    if (parsed == null || parsed.type != InternetAddressType.IPv4) return false;
    final b = parsed.rawAddress;
    if (b[0] == 10) return true;
    if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
    if (b[0] == 192 && b[1] == 168) return true;
    return false;
  }
}

class SyncPairCode {
  final String host;
  final int port;
  final String pin;
  final String token;

  const SyncPairCode({
    required this.host,
    required this.port,
    required this.pin,
    required this.token,
  });

  Uri toQrUri() => Uri(
        scheme: 'isme-sync',
        host: 'v1',
        queryParameters: {
          'host': host,
          'port': '$port',
          'pin': pin,
          'token': token,
        },
      );

  static SyncPairCode parse(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'isme-sync' || uri.host != 'v1') {
      throw const FormatException('Invalid isme-sync QR code');
    }
    final host = uri.queryParameters['host']?.trim() ?? '';
    final port = int.tryParse(uri.queryParameters['port'] ?? '') ?? 0;
    final pin = uri.queryParameters['pin']?.trim() ?? '';
    final token = uri.queryParameters['token']?.trim() ?? '';
    if (!LibrarySync.isPrivateLanHost(host)) {
      throw const FormatException('Sync host must be on the local network');
    }
    if (port < 1 || port > 65535 || !RegExp(r'^\d{6}$').hasMatch(pin) ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(token)) {
      throw const FormatException('Invalid sync pairing parameters');
    }
    return SyncPairCode(host: host, port: port, pin: pin, token: token);
  }
}

/// Ephemeral LAN HTTP receiver (5-minute TTL) for TV or Desktop.
class LibrarySyncServer {
  final HttpServer _server;
  final ProfileStore store;
  final SyncPairCode pairCode;
  final void Function(LibrarySyncResult)? onReceived;
  Timer? _expiryTimer;
  bool _closed = false;

  LibrarySyncServer._(this._server, this.store, this.pairCode, this.onReceived);

  static Future<LibrarySyncServer> start(
    ProfileStore store, {
    InternetAddress? bindAddress,
    String? advertisedHost,
    Duration ttl = const Duration(minutes: 5),
    void Function(LibrarySyncResult)? onReceived,
  }) async {
    final random = Random.secure();
    final pin = List.generate(6, (_) => random.nextInt(10)).join();
    final token = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final server = await HttpServer.bind(bindAddress ?? InternetAddress.loopbackIPv4, 0);
    final host = advertisedHost ?? server.address.address;
    final code = SyncPairCode(host: host, port: server.port, pin: pin, token: token);
    final receiver = LibrarySyncServer._(server, store, code, onReceived);
    receiver._listen();
    receiver._expiryTimer = Timer(ttl, () => unawaited(receiver.close()));
    return receiver;
  }

  void _listen() {
    _server.listen((req) async {
      try {
        if (req.method != 'POST' || req.uri.path != '/v1/sync') {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final pin = req.headers.value('x-sync-pin') ?? '';
        final token = req.headers.value('x-sync-token') ?? '';
        if (!_constantTimeEquals(pin, pairCode.pin) || !_constantTimeEquals(token, pairCode.token)) {
          req.response.statusCode = HttpStatus.unauthorized;
          req.response.write(jsonEncode({'error': 'Invalid PIN or token'}));
          await req.response.close();
          return;
        }
        final chunks = <int>[];
        await for (final chunk in req) {
          if (chunks.length + chunk.length > LibrarySyncSnapshot.maxPayloadBytes) {
            req.response.statusCode = HttpStatus.requestEntityTooLarge;
            await req.response.close();
            return;
          }
          chunks.addAll(chunk);
        }
        final snapshot = LibrarySyncSnapshot.decode(utf8.decode(chunks));
        final result = await LibrarySync.importSnapshot(store, snapshot);
        onReceived?.call(result);
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'ok': true,
          'profilesImported': result.profilesImported,
          'profilesSkipped': result.profilesSkipped,
        }));
        await req.response.close();
      } catch (e) {
        req.response.statusCode = HttpStatus.badRequest;
        req.response.write(jsonEncode({'error': e.toString()}));
        await req.response.close();
      }
    });
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _expiryTimer?.cancel();
    await _server.close(force: true);
  }
}

/// LAN HTTP sender for Phone / Desktop to push a snapshot to a scanned QR code.
class LibrarySyncClient {
  static Future<LibrarySyncResult> pushSnapshot(
    SyncPairCode code,
    LibrarySyncSnapshot snapshot, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.post(code.host, code.port, '/v1/sync').timeout(timeout);
      req.headers.contentType = ContentType.json;
      req.headers.set('x-sync-pin', code.pin);
      req.headers.set('x-sync-token', code.token);
      req.write(snapshot.encode());
      final resp = await req.close().timeout(timeout);
      final body = await utf8.decoder.bind(resp).join();
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException('Sync failed (HTTP ${resp.statusCode}): $body');
      }
      final data = jsonDecode(body) as Map;
      return LibrarySyncResult(
        profilesImported: (data['profilesImported'] as num?)?.toInt() ?? 0,
        profilesSkipped: (data['profilesSkipped'] as num?)?.toInt() ?? 0,
      );
    } finally {
      client.close(force: true);
    }
  }
}

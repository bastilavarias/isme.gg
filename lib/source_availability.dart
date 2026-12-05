import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SourceAvailability {
  found, limited, unavailable, unverified, comingSoon;
  static SourceAvailability parse(String value) => values.firstWhere(
    (s) => s.name == value, orElse: () => unverified);
  Duration get ttl => switch(this) {
    found => const Duration(hours: 6),
    limited || unavailable => const Duration(minutes: 30),
    _ => const Duration(minutes: 2),
  };
  String get label => switch(this) {
    found => 'Playback unverified',
    limited => 'Limited availability · unverified',
    unavailable => 'No results found',
    unverified => 'Unable to verify availability',
    comingSoon => 'Coming soon',
  };
}

/// Small, bounded device-local memo. No source addresses or credentials stored.
class SourceAvailabilityService {
  SourceAvailabilityService({this.persist = true, DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  static final shared = SourceAvailabilityService();
  static const _storageKey = 'source.availability.v2';
  final bool persist;
  final DateTime Function() clock;
  final _cache = <String, ({SourceAvailability status, DateTime until})>{};
  final _inFlight = <String, Future<SourceAvailability>>{};
  Future<void>? _restoreTask;
  bool _restored = false;
  SharedPreferences? _prefs;
  int _epoch=0;
  Future<void> _writes=Future.value();
  Future<void> clear() async {
    if(persist&&!_restored)await (_restoreTask??=_restore());
    _epoch++;
    _cache.clear();
    await _writes;
    if(persist){
      _prefs=await SharedPreferences.getInstance();
      if(!await _prefs!.remove(_storageKey)) {
        throw StateError('Could not clear source availability cache');
      }
    }
  }
  Future<void> _restore() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(_prefs!.getString(_storageKey) ?? '{}');
      if (raw is! Map) return;
      for (final row in raw.entries.take(150)) {
        if (row.key is! String || row.value is! List) continue;
        final value = row.value as List;
        if (value.length != 2 || value[0] is! String || value[1] is! int) continue;
        final until = DateTime.fromMillisecondsSinceEpoch(value[1] as int);
        if (until.isAfter(clock())) {
          _cache[row.key as String] = (status: SourceAvailability.parse(value[0] as String), until: until);
        }
      }
    } catch (_) {
      // A missing or invalid device cache must not block discovery.
    } finally {
      _restored = true;
    }
  }
  void _save() {
    final epoch=_epoch;
    _writes=_writes.then((_)async{
      if(epoch!=_epoch)return;
      try {
        await _prefs?.setString(_storageKey, jsonEncode({
          for (final row in _cache.entries) row.key: [row.value.status.name, row.value.until.millisecondsSinceEpoch],
        }));
      } catch (_) {}
    });
  }
  Future<SourceAvailability> check(String key, Future<String> Function() lookup,
      {bool force = false, bool Function()? isCurrent}) async {
    if (persist && !_restored) await (_restoreTask ??= _restore());
    if (isCurrent?.call() == false) return SourceAvailability.unverified;
    final running = _inFlight[key];
    if (running != null) return running;
    final old = _cache[key];
    if (!force && old != null && old.until.isAfter(clock())) return old.status;
    if (_inFlight.length >= 2) return SourceAvailability.unverified;
    // Keep the lane occupied until the real lookup finishes, even if the UI
    // times out. Never accumulate a request queue.
    final task = Future<String>.sync(lookup).then(SourceAvailability.parse,
      onError: (Object _) => SourceAvailability.unverified);
    _inFlight[key] = task;
    final epoch=_epoch;
    try {
      final result = await task;
      if(epoch!=_epoch)return result;
      _cache.removeWhere((_, value) => !value.until.isAfter(clock()));
      _cache.remove(key);
      _cache[key] = (status: result, until: clock().add(result.ttl));
      while (_cache.length > 150) { _cache.remove(_cache.keys.first); }
      _save();
      return result;
    } finally { _inFlight.remove(key); }
  }
}

/// Fixed-height inline status; debounce quick navigation and ignore stale results.
class SourceAvailabilityIndicator extends StatefulWidget {
  final String mediaKey;
  final Future<String> Function() lookup;
  final bool comingSoon, allowRetry;
  final SourceAvailabilityService? service;
  const SourceAvailabilityIndicator({super.key, required this.mediaKey,
    required this.lookup, this.comingSoon = false, this.allowRetry = true, this.service});
  @override State<SourceAvailabilityIndicator> createState() => _SourceAvailabilityIndicatorState();
}
class _SourceAvailabilityIndicatorState extends State<SourceAvailabilityIndicator> {
  static const _debounceDelay = Duration(milliseconds: 300);
  static const _foregroundDeadline = Duration(seconds: 5);
  Timer? _debounce;
  int _revision = 0;
  SourceAvailability? _status;
  @override void initState() { super.initState(); _schedule(); }
  @override void didUpdateWidget(covariant SourceAvailabilityIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaKey != widget.mediaKey || oldWidget.comingSoon != widget.comingSoon) _schedule();
  }
  void _schedule({bool force = false}) {
    _debounce?.cancel();
    final revision = ++_revision;
    final key = widget.mediaKey, lookup = widget.lookup;
    _status = widget.comingSoon ? SourceAvailability.comingSoon : null;
    if (widget.comingSoon) return;
    _debounce = Timer(_debounceDelay, () async {
      bool isCurrent() => mounted && revision == _revision;
      var expired = false;
      final service = widget.service ?? SourceAvailabilityService.shared;
      final value = await service.check(key, lookup, force: force,
        isCurrent: () => isCurrent() && !expired,
      ).timeout(_foregroundDeadline - _debounceDelay, onTimeout: () {
        expired = true;
        return SourceAvailability.unverified;
      });
      if (isCurrent()) setState(() => _status = value);
    });
  }
  @override void dispose() { ++_revision; _debounce?.cancel(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final status = _status;
    final color = Theme.of(context).colorScheme.onSurface.withValues(alpha: .65);
    final retry = widget.allowRetry && (status == SourceAvailability.unavailable || status == SourceAvailability.unverified);
    final content = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(switch(status) {
        SourceAvailability.found => Icons.info_outline,
        SourceAvailability.limited => Icons.info_outline,
        SourceAvailability.unavailable => Icons.info_outline,
        SourceAvailability.unverified => Icons.help_outline,
        SourceAvailability.comingSoon => Icons.schedule,
        null => Icons.hourglass_empty,
      }, size: 13, color: color),
      const SizedBox(width: 5),
      Flexible(child: Text(status?.label ?? 'Checking availability…', maxLines: 1,
        overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: color))),
      if (retry) ...[const SizedBox(width: 7), Icon(Icons.refresh, size: 13, color: color)],
    ]);
    return SizedBox(height: 20, child: Align(alignment: Alignment.centerLeft,
      child: retry ? Semantics(button: true, label: 'Check source availability again',
        child: InkWell(onTap: () => setState(() => _schedule(force: true)),
          borderRadius: BorderRadius.circular(3), child: content))
        : content));
  }
}

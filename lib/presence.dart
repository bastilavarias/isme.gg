import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const presencePreferenceKey = 'anonymous_presence_enabled';

String _sessionId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

typedef PresenceRequest = Future<int?> Function(bool online, String id);

Future<int?> _sendPresence(bool online, String id) async {
  final client = http.Client();
  try {
    final uri = Uri.parse('https://isme-presence.techisnotconstant.shop/presence');
    final request = http.Request(online ? 'POST' : 'DELETE', uri)
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({'session_id': id});
    final response = await (() async {
      final streamed = await client.send(request);
      return http.Response.fromStream(streamed);
    })().timeout(const Duration(seconds: 3));
    if (response.statusCode != 200) return null;
    final data = jsonDecode(response.body);
    final count = data is Map ? data['online'] : null;
    return count is int && count >= 0 && (!online || count > 0) ? count : null;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// Serializes lifecycle updates; stale responses never restore the indicator.
class PresenceController extends ChangeNotifier {
  PresenceController({PresenceRequest? request, String? sessionId})
      : _request = request ?? _sendPresence, _id = sessionId ?? _sessionId();
  final PresenceRequest _request;
  final String _id;
  Timer? _timer;
  bool _active = false, _busy = false, _pending = false, _disposed = false;
  int _generation = 0;
  int? _online;
  int? get online => _online;

  void _publish(int? count) {
    if (_disposed || _online == count) return;
    _online = count;
    notifyListeners();
  }

  void setActive(bool active) {
    if (_disposed || active == _active) return;
    _active = active;
    _generation++;
    _timer?.cancel();
    _timer = null;
    if (!active) _publish(null);
    _pending = true;
    if (active) {
      _timer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!_busy) unawaited(_drain());
      });
    }
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_busy) return;
    _busy = true;
    try {
      do {
        _pending = false;
        final active = _active, generation = _generation;
        int? count;
        try {
          count = await _request(active, _id).timeout(const Duration(seconds: 3));
        } catch (_) {
          count = null;
        }
        if (active && generation == _generation && _active) _publish(count);
      } while (_pending);
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    setActive(false);
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

class PresenceScope extends StatefulWidget {
  final Widget child;
  final bool desktop;
  const PresenceScope({super.key, required this.child, this.desktop = false});
  static _PresenceScopeState? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PresenceData>()?.state;
  @override
  State<PresenceScope> createState() => _PresenceScopeState();
}

class _PresenceScopeState extends State<PresenceScope> with WidgetsBindingObserver {
  final controller = PresenceController();
  SharedPreferences? _prefs;
  bool enabled = false;
  bool _foreground = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller.addListener(_changed);
    _foreground = _isActive(WidgetsBinding.instance.lifecycleState);
    unawaited(_load());
  }
  bool _isActive(AppLifecycleState? state) => widget.desktop
      ? state != AppLifecycleState.detached
      : state == null || state == AppLifecycleState.resumed ||
          state == AppLifecycleState.inactive;
  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      _prefs = prefs;
      setState(() => enabled = prefs.getBool(presencePreferenceKey) ?? true);
      controller.setActive(enabled && _foreground);
    } catch (_) {}
  }
  Future<void> setEnabled(bool value) async {
    final prefs = _prefs;
    if (prefs == null) return;
    setState(() => enabled = value);
    controller.setActive(enabled && _foreground);
    try { await prefs.setBool(presencePreferenceKey, value); } catch (_) {}
  }
  void _changed() { if (mounted) setState(() {}); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _isActive(state);
    controller.setActive(enabled && _foreground);
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_changed);
    controller.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => _PresenceData(
    state: this, online: controller.online, enabled: enabled, child: widget.child);
}

class _PresenceData extends InheritedWidget {
  final _PresenceScopeState state;
  final int? online;
  final bool enabled;
  const _PresenceData({required this.state, required this.online,
    required this.enabled, required super.child});
  @override
  bool updateShouldNotify(_PresenceData oldWidget) =>
      online != oldWidget.online || enabled != oldWidget.enabled;
}

class PresenceIndicator extends StatelessWidget {
  final bool compact;
  final Color? color;
  const PresenceIndicator({super.key, this.compact = false, this.color});
  @override
  Widget build(BuildContext context) {
    final count = context.dependOnInheritedWidgetOfExactType<_PresenceData>()?.online;
    if (count == null) return const SizedBox.shrink();
    final label = '$count Online';
    final style = TextStyle(fontSize: 12, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant);
    return Semantics(label: label, child: ExcludeSemantics(child: compact
      ? Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.circle, size: 8, color: Color(0xFF22C55E)),
          const SizedBox(height: 3), Text('$count', style: style),
        ])
      : Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.circle, size: 8, color: Color(0xFF22C55E)),
          const SizedBox(width: 6), Text(label, style: style),
        ])));
  }
}

class PresencePreference extends StatelessWidget {
  const PresencePreference({super.key});
  @override
  Widget build(BuildContext context) {
    final scope = PresenceScope.of(context);
    if (scope == null) return const SizedBox.shrink();
    return SwitchListTile(
      title: const Text('Anonymous online count'),
      subtitle: const Text('Share a temporary random session ID to count active apps. No watch history or device identifiers.'),
      value: scope.enabled,
      onChanged: (value) => unawaited(scope.setEnabled(value)),
    );
  }
}

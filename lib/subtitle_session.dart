import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

/// External captions are validated once per selection and either rendered by
/// the compatibility overlay or attached to the native decoder.
/// A new playback generation invalidates requests and their per-media cache.
class SubtitleSession extends ChangeNotifier {
  static const maxOffset = Duration(seconds: 30);
  int _revision = 0;
  final Map<int, ({String raw, WebVTTCaptionFile file})> _cache = {};
  WebVTTCaptionFile? _active;
  Duration _offset = Duration.zero;
  int? selectedId;
  String? selectedLabel;

  Duration get offset => _offset;
  bool get hasOverlay => _active != null;

  int begin() => ++_revision;
  bool isCurrent(int revision) => revision == _revision;

  void setOffset(Duration value) {
    final clamped = Duration(
      milliseconds: value.inMilliseconds.clamp(-maxOffset.inMilliseconds, maxOffset.inMilliseconds),
    );
    if (clamped == _offset) return;
    _offset = clamped;
    notifyListeners();
  }

  void shiftOffset(Duration delta) => setOffset(_offset + delta);

  static String formatOffset(Duration offset) {
    final ms = offset.inMilliseconds;
    if (ms == 0) return '0.0s';
    final sign = ms > 0 ? '+' : '-';
    final absMs = ms.abs();
    final whole = absMs ~/ 1000;
    final rem = absMs % 1000;
    if (rem == 0) return '$sign$whole.0s';
    final frac = rem.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '$sign$whole.${frac}s';
  }

  void reset() {
    begin();
    _cache.clear();
    _active = null;
    _offset = Duration.zero;
    selectedId = null;
    selectedLabel = null;
    notifyListeners();
  }

  bool clear(int revision) {
    if (!isCurrent(revision)) return false;
    _active = null;
    selectedId = null;
    selectedLabel = null;
    notifyListeners();
    return true;
  }

  Future<bool> select(int revision, int id, Future<String> Function(int) fetch, {String? label, Future<void> Function(String)? attach, Future<void> Function()? beforeOverlay}) async {
    if (!isCurrent(revision)) return false;
    final cached = id>=0?_cache[id]:null;
    final raw = cached?.raw ?? await fetch(id);
    final file = cached?.file ?? WebVTTCaptionFile(raw);
    if (!isCurrent(revision)) return false;
    if (file.captions.isEmpty) throw const FormatException('Empty subtitles');
    if (attach != null) {
      await attach(raw);
      if (!isCurrent(revision)) return false;
    }else if(beforeOverlay!=null){
      await beforeOverlay();
      if(!isCurrent(revision))return false;
    }
    if(cached==null&&id>=0){
      if(_cache.length>=4)_cache.remove(_cache.keys.first);
      _cache[id]=(raw:raw,file:file);
    }
    _active = attach == null ? file : null;
    selectedId = id;
    selectedLabel = label;
    notifyListeners();
    return true;
  }

  String textAt(Duration position) {
    final captions = _active?.captions;
    if (captions == null) return '';
    final shifted = position - _offset;
    if (shifted < Duration.zero) return '';
    // Retain overlapping cues and work after arbitrary seeks, including backwards.
    return captions.where((cue) => cue.start <= shifted && shifted < cue.end)
        .map((cue) => cue.text).join('\n');
  }
}

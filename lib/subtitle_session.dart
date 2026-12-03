import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

/// External captions are display state, not part of the video controller.
/// A new playback generation invalidates requests and their per-media cache.
class SubtitleSession extends ChangeNotifier {
  int _revision = 0;
  final Map<int, WebVTTCaptionFile> _cache = {};
  WebVTTCaptionFile? _active;
  int? selectedId;
  String? selectedLabel;

  int begin() => ++_revision;
  bool isCurrent(int revision) => revision == _revision;

  void reset() {
    begin();
    _cache.clear();
    _active = null;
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

  Future<bool> select(int revision, int id, Future<String> Function(int) fetch, {String? label}) async {
    if (!isCurrent(revision)) return false;
    final cached = _cache[id];
    final file = cached ?? WebVTTCaptionFile(await fetch(id));
    if (!isCurrent(revision)) return false;
    if (file.captions.isEmpty) throw const FormatException('Empty subtitles');
    if (cached == null) {
      if (_cache.length >= 4) _cache.remove(_cache.keys.first);
      _cache[id] = file;
    }
    _active = file;
    selectedId = id;
    selectedLabel = label;
    notifyListeners();
    return true;
  }

  String textAt(Duration position) {
    final captions = _active?.captions;
    if (captions == null) return '';
    // Retain overlapping cues and work after arbitrary seeks, including backwards.
    return captions.where((cue) => cue.start <= position && position < cue.end)
        .map((cue) => cue.text).join('\n');
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'design.dart';

/// Shared visual feedback for mobile, TV and desktop. Null means unknown progress.
class PlaybackLoadingBar extends StatelessWidget {
  final double? progress;
  const PlaybackLoadingBar({super.key, this.progress});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 240,
    child: LinearProgressIndicator(
      value: progress,
      minHeight: 4,
      borderRadius: const BorderRadius.all(Radius.circular(4)),
      color: CinemaColors.accent,
      backgroundColor: const Color(0xFF35312E),
      semanticsLabel: 'Playback loading',
    ),
  );
}

/// Presentation only: never changes playback deadlines or reports fake progress.
String playbackLoadingCaption(String caption, Duration elapsed) {
  if (caption == 'Closing playback…' || caption == 'Recovering playback…' ||
      caption == 'Retrying playback…') return caption;
  if (elapsed >= const Duration(seconds: 25)) return 'Taking a little longer…';
  if (elapsed >= const Duration(seconds: 10)) return 'Still preparing your video…';
  return caption;
}

class PlaybackLoadingCaption extends StatefulWidget {
  final String caption;
  final TextStyle? style;
  const PlaybackLoadingCaption({super.key, required this.caption, this.style});
  @override
  State<PlaybackLoadingCaption> createState() => _PlaybackLoadingCaptionState();
}

class _PlaybackLoadingCaptionState extends State<PlaybackLoadingCaption> {
  final _clock = Stopwatch();
  Timer? _first, _second;
  @override
  void initState() {
    super.initState();
    _clock.start();
    _first = Timer(const Duration(seconds: 10), _refresh);
    _second = Timer(const Duration(seconds: 25), _refresh);
  }
  void _refresh() { if (mounted) setState(() {}); }
  @override
  void dispose() {
    _first?.cancel();
    _second?.cancel();
    _clock.stop();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    // Timer callbacks also make this deterministic under Flutter widget tests.
    final elapsed = _second?.isActive == false ? const Duration(seconds: 25)
      : _first?.isActive == false ? const Duration(seconds: 10) : _clock.elapsed;
    final caption = playbackLoadingCaption(widget.caption, elapsed);
    return Semantics(liveRegion: true, child: AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
      child: Text(caption, key: ValueKey(caption), textAlign: TextAlign.center,
        style: widget.style),
    ));
  }
}

import 'package:flutter/widgets.dart';

/// Visibility is not playback intent. Only TV keeps the original focus-loss
/// pause behavior. Explicit pause is never converted into an automatic play.
bool pauseForLifecycle(AppLifecycleState state,{required bool tv}) =>
    state==AppLifecycleState.detached || (tv&&state!=AppLifecycleState.resumed);
bool playbackVisible(AppLifecycleState state) =>
    state==AppLifecycleState.resumed||state==AppLifecycleState.inactive;

# libtorrent4j's native code resolves the generated SWIG bridge by JVM name.
# Preserve JNI upcalls, including methods with no Java callers and their types.
-keep class org.libtorrent4j.swig.** { *; }

# Pinned Android video_player registry is read by EmbeddedSubtitleBridge.
-keepclassmembers class io.flutter.plugins.videoplayer.VideoPlayerPlugin {
    private android.util.LongSparseArray videoPlayers;
}

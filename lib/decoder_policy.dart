/// One automatic Android playback path. Media3 handles decoding; the local
/// content URI exposes verified media bytes and bounded torrent read priorities.
abstract final class DecoderPolicy {
  static const androidTransport='direct';
  static bool fastStartupFor(String transport)=>transport==androidTransport;
  static bool adaptiveBufferingFor(String transport)=>transport==androidTransport;
}

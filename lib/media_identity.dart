/// Checks provider-qualified identity at metadata and playback boundaries.
/// Titles are display labels, not identifiers.
class MediaIdentity {
  static final _imdb = RegExp(r'^imdb:(tt[0-9]{7,10})(?::s[0-9]+:e[0-9]+)?$');
  static final _tmdb = RegExp(r'^tmdb:(movie|tv):([1-9][0-9]{0,8})(?::s[0-9]+:e[0-9]+)?$');
  static String? imdb(String id) => _imdb.firstMatch(id)?.group(1);
  static int? tmdb(String id) => int.tryParse(_tmdb.firstMatch(id)?.group(2) ?? '');
  static bool valid(String id, {required bool episodic, int tmdbId = 0}) {
    if (_imdb.hasMatch(id)) return episodic || !id.contains(':s');
    final match = _tmdb.firstMatch(id);
    if (match == null) return false;
    return (match.group(1) == 'tv') == episodic &&
        (episodic || !id.contains(':s')) &&
        (tmdbId <= 0 || tmdbId == tmdb(id));
  }

  /// Only reject artwork when the provider URL exposes a contradictory IMDb ID.
  /// Opaque TMDB paths cannot independently prove identity.
  static String artwork(String id, String url) {
    final expected = imdb(id);
    final uri = Uri.tryParse(url);
    if (expected == null || uri == null || uri.host != 'images.metahub.space') return url;
    final ids = uri.pathSegments.where((s) => RegExp(r'^tt[0-9]{7,10}$').hasMatch(s));
    return ids.any((value) => value != expected) ? '' : url;
  }

  static int? releaseYear(String value) =>
      int.tryParse(RegExp(r'^(\d{4})(?:$|\D)').firstMatch(value.trim())?.group(1) ?? '');

  /// Exact external IDs are authoritative. Distinct known years are not
  /// interchangeable when comparing aliases across metadata providers.
  static bool compatibleYears(String a, String b) {
    final left = releaseYear(a), right = releaseYear(b);
    return left == null || right == null || left == right;
  }

  /// Accept only explicit duration formats used by catalog adapters.
  static Duration? catalogRuntime(String raw) {
    final value=raw.trim().toLowerCase();
    final minutes=RegExp(r'^(\d{1,4})(?:\s*(?:m|min|mins|minute|minutes))?$').firstMatch(value);
    final hours=RegExp(r'^(\d{1,2})\s*(?:h|hr|hrs|hour|hours)(?:\s*(\d{1,2})\s*(?:m|min|mins|minute|minutes))?$').firstMatch(value);
    final remainder=int.tryParse(hours?[2]??'0')??0;
    if(remainder>=60)return null;
    final total=minutes!=null?int.parse(minutes[1]!):hours!=null
        ?int.parse(hours[1]!)*60+remainder:0;
    return total>0&&total<=1440?Duration(minutes:total):null;
  }

  /// Runtime is corroborating evidence, not proof of identity.
  /// Allow alternate cuts within the larger of 20 minutes or 20 percent.
  /// Missing/nonpositive durations are unverified, not contradictory evidence.
  /// Other mandatory identity checks remain independent of this guard.
  static String? runtimeRejection(Duration? expected,Duration actual) {
    if(expected==null||expected<=Duration.zero||actual<=Duration.zero)return null;
    final tolerance=(expected.inMilliseconds*.2).round();
    const floor=20*60*1000;
    if((actual.inMilliseconds-expected.inMilliseconds).abs()>(tolerance>floor?tolerance:floor)){
      return 'Movie runtime mismatch';
    }
    return null;
  }

  /// Match the generation returned by the start request before consuming
  /// any status fields, including errors and candidate lists.
  static bool sessionFor(Map<String, dynamic> state, String expectedId, int generation) =>
      state['id'] == expectedId && state['generation'] == generation;

  static bool readyFor(Map<String, dynamic> state, String expectedId,
      {String expectedEpisode = '', bool manual = false}) {
    return state['status'] == 'ready' && resolvedFor(state,expectedId,
        expectedEpisode:expectedEpisode,manual:manual);
  }

  static bool resolvedFor(Map<String,dynamic> state,String expectedId,
      {String expectedEpisode='',bool manual=false}) {
    if(state['id']!=expectedId)return false;
    if (manual) return true;
    final expected = expectedEpisode.isNotEmpty ? expectedEpisode : imdb(expectedId);
    if (expected == null) {
      // TMDB episode IDs are mapped on the native side; check the episode suffix.
      final match = RegExp(r':s([0-9]+):e([0-9]+)$').firstMatch(expectedId);
      final resolved = state['imdbId'];
      return match != null && resolved is String &&
          RegExp(r'^tt[0-9]{7,10}:[0-9]+:[0-9]+$').hasMatch(resolved) &&
          resolved.endsWith(':${match.group(1)}:${match.group(2)}');
    }
    final suffix = RegExp(r':s([0-9]+):e([0-9]+)$').firstMatch(expectedId);
    final target = suffix == null ? expected : '$expected:${suffix.group(1)}:${suffix.group(2)}';
    return state['imdbId'] == target;
  }
}

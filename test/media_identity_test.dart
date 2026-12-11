import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/media_identity.dart';
import 'package:ismegg/playback_recovery.dart';

void main() {
  test('runtime parser accepts catalog formats without guessing',(){
    for(final value in ['180','180 min','3h','3 hr','3 hours']){
      expect(MediaIdentity.catalogRuntime(value),const Duration(minutes:180));
    }
    expect(MediaIdentity.catalogRuntime('2h 45m'),const Duration(minutes:165));
    for(final value in ['','0','unknown','2026','1080p','60-180 min','-1','2h 60m']){
      expect(MediaIdentity.catalogRuntime(value),isNull);
    }
  });
  test('runtime guard rejects a one-hour remake before playback',(){
    const expected=Duration(hours:3);
    expect(MediaIdentity.runtimeRejection(expected,const Duration(hours:1)),'Movie runtime mismatch');
    // Owner's observed duration discrepancy, represented solely as numbers.
    expect(MediaIdentity.runtimeRejection(const Duration(milliseconds:10380000),
      const Duration(milliseconds:5163456)),'Movie runtime mismatch');
    expect(MediaIdentity.runtimeRejection(expected,const Duration(minutes:165)),isNull);
    expect(MediaIdentity.runtimeRejection(expected,const Duration(minutes:216)),isNull);
    expect(MediaIdentity.runtimeRejection(expected,const Duration(minutes:217)),'Movie runtime mismatch');
    expect(MediaIdentity.runtimeRejection(expected,const Duration(minutes:144)),isNull);
    expect(MediaIdentity.runtimeRejection(expected,const Duration(minutes:143)), 'Movie runtime mismatch');
    expect(MediaIdentity.runtimeRejection(null,const Duration(hours:1)),isNull);
    expect(classifyPlaybackError('Movie runtime mismatch'),PlaybackFault.internal);
    expect(runtimeFailureMessage('Movie runtime mismatch'),isNotNull);
  });
  test('alternate cuts accept the inclusive 20 minute minimum in both directions',(){
    const expected=Duration(minutes:90);
    expect(MediaIdentity.runtimeRejection(expected,const Duration(minutes:70)),isNull);
    expect(MediaIdentity.runtimeRejection(expected,const Duration(minutes:110)),isNull);
    expect(MediaIdentity.runtimeRejection(expected,const Duration(minutes:70,milliseconds:-1)),'Movie runtime mismatch');
    expect(MediaIdentity.runtimeRejection(expected,const Duration(minutes:110,milliseconds:1)),'Movie runtime mismatch');
    expect(MediaIdentity.runtimeRejection(const Duration(minutes:60),const Duration(minutes:76)),isNull);
    expect(MediaIdentity.runtimeRejection(const Duration(minutes:60),const Duration(minutes:81)),'Movie runtime mismatch');
    expect(MediaIdentity.runtimeRejection(const Duration(minutes:120),const Duration(minutes:144)),isNull);
    expect(MediaIdentity.runtimeRejection(const Duration(minutes:120),const Duration(minutes:145)),'Movie runtime mismatch');
  });
  test('missing decoder duration is unverified rather than an identity rejection',(){
    const expected=Duration(minutes:90);
    expect(MediaIdentity.runtimeRejection(expected,Duration.zero),isNull);
    expect(MediaIdentity.runtimeRejection(expected,const Duration(milliseconds:-1)),isNull);
    expect(MediaIdentity.runtimeRejection(null,Duration.zero),isNull);
    expect(MediaIdentity.runtimeRejection(Duration.zero,expected),isNull);
  });
  test('rejects contradictory TMDB identity and preserves media kind', () {
    expect(MediaIdentity.valid('tmdb:movie:42', episodic: false, tmdbId: 42), isTrue);
    expect(MediaIdentity.valid('tmdb:movie:42', episodic: false, tmdbId: 43), isFalse);
    expect(MediaIdentity.valid('tmdb:tv:42', episodic: false), isFalse);
    expect(MediaIdentity.valid('tmdb:tv:42:s2:e3', episodic: true), isTrue);
  });
  test('remakes and conflicting IMDb IDs cannot be merged as aliases', () {
    const first = Movie(id: 'imdb:tt1234567', title: 'Fixture', year: '1999', tmdbId: 42);
    const remake = Movie(id: 'imdb:tt7654321', title: 'Fixture', year: '2025', tmdbId: 42);
    const alias = Movie(id: 'tmdb:movie:42', title: 'Fixture', year: '1999', tmdbId: 42);
    const wrongYear = Movie(id: 'tmdb:movie:42', title: 'Fixture', year: '2025', tmdbId: 42);
    expect(BookmarkStore.same(first, remake), isFalse);
    expect(BookmarkStore.same(first, alias), isTrue);
    expect(BookmarkStore.same(first, wrongYear), isFalse);
    expect(MediaIdentity.releaseYear('2020–2025'), 2020);
  });
  test('known wrong IMDb artwork is removed, opaque URLs are unchanged', () {
    final m = Movie.fromJson({
      'id': 'imdb:tt1234567', 'title': 'Fixture',
      'poster': 'https://images.metahub.space/poster/small/tt7654321/img',
      'backdrop': 'https://image.tmdb.org/t/p/w1280/example.jpg',
    });
    expect(m.poster, isEmpty);
    expect(m.backdrop, isNotEmpty);
    expect(MediaIdentity.artwork(m.id, 'https://images.metahub.space/poster/small/tt1234567/img'), isNotEmpty);
  });
  test('known future dates block movies and individual episodes, not unknown dates',(){
    final now=DateTime(2026,12,10);
    const upcoming=Movie(id:'imdb:tt1234567',title:'Fixture',releaseDate:'2026-12-11');
    const episode=Movie(id:'imdb:tt1234567:s1:e2',title:'Fixture',type:'Series',releaseDate:'2026-12-11');
    const unknown=Movie(id:'imdb:tt1234567:s1:e2',title:'Fixture',type:'Series',year:'2099');
    expect(upcoming.comingSoonAt(now),isTrue);
    expect(episode.comingSoonAt(now),isTrue);
    expect(unknown.comingSoonAt(now),isFalse);
  });
  test('same media but stale native generation is not a valid status', () {
    final state = <String,dynamic>{'status':'ready','id':'imdb:tt1234567',
      'imdbId':'tt1234567','generation':12};
    expect(MediaIdentity.sessionFor(state,'imdb:tt1234567',12),isTrue);
    expect(MediaIdentity.sessionFor(state,'imdb:tt1234567',13),isFalse);
    expect(MediaIdentity.sessionFor({...state,'generation':null},'imdb:tt1234567',12),isFalse);
    expect(MediaIdentity.sessionFor({...state,'id':'imdb:tt7654321'},'imdb:tt1234567',12),isFalse);
  });
  test('stale sessions and incorrect episodes cannot be adopted', () {
    final state = <String,dynamic>{'status':'ready','id':'imdb:tt1234567:s1:e2','imdbId':'tt1234567:1:2'};
    expect(MediaIdentity.readyFor(state,'imdb:tt1234567:s1:e2'), isTrue);
    expect(MediaIdentity.readyFor(state,'imdb:tt1234567:s1:e3'), isFalse);
    expect(MediaIdentity.readyFor({...state,'imdbId':'tt1234567:1:3'},'imdb:tt1234567:s1:e2'), isFalse);
    final desktop = {...state,'id':'imdb:tt1234567'};
    expect(MediaIdentity.readyFor(desktop,'imdb:tt1234567',expectedEpisode:'tt1234567:1:2'), isTrue);
    expect(MediaIdentity.readyFor(desktop,'imdb:tt1234567',expectedEpisode:'tt1234567:1:3'), isFalse);
    final tmdb = {...state,'id':'tmdb:tv:42:s1:e2'};
    expect(MediaIdentity.readyFor(tmdb,'tmdb:tv:42:s1:e2'), isTrue);
    expect(MediaIdentity.readyFor({...tmdb,'imdbId':'tt1234567:2:2'},'tmdb:tv:42:s1:e2'), isFalse);
  });
}

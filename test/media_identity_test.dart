import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/media_identity.dart';

void main() {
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

import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/features/music/archive_music_catalog.dart';
void main(){
  test('licensed netlabel file identifiers are stable, audio-only and path safe',(){
    expect(archiveTrackId('NS050','track.mp3'),'ia:NS050:dHJhY2subXAz');
    for(final filename in ['../track.mp3','sub/track.mp3','video.mp4','a\\b.mp3']){
      expect(archiveTrackId('NS050',filename),isNull);
    }
    expect(archiveTrackId('../escape','track.mp3'),isNull);
  });
  test('only explicit Creative Commons audio licenses and public MP3 files are accepted',(){
    const license='https://creativecommons.org/licenses/by-nc-sa/4.0/';
    expect(archiveLicense(license),isTrue);
    expect(archiveLicense('https://creativecommons.org.evil.test/licenses/by/4.0/'),isFalse);
    expect(archiveLicense('https://creativecommons.org/licenses/by/4.0/?x=1'),isFalse);
    final tracks=archiveTracks('NS050',{
      'metadata':{'mediatype':'audio','licenseurl':license,'creator':'Artist'},
      'files':[
        {'name':'track.mp3','format':'MP3','title':'Song'},
        {'name':'private.mp3','format':'MP3','private':'true'},
        {'name':'movie.mp4','format':'MPEG4'},
        {'name':'denied.mp3','format':'MP3','licenseurl':'all rights reserved'},
      ],
    });
    expect(tracks.length,1);expect(tracks.single['label'],'Song');
    expect(tracks.single['channel'],'Artist');expect(tracks.single['license'],license);
    expect(archiveTracks('NS050',{'metadata':{'mediatype':'audio','licenseurl':license,'access-restricted-item':true},'files':[]}),isEmpty);
  });
}

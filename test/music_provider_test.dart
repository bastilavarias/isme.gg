import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/addons/music_provider.dart';

void main() {
  String request(String action,String value) => jsonEncode({'action':action,'value':value});
  test('browse and search build in-app provider destinations', () {
    expect(MusicAction.parse(request('browse','')).destination.toString(),
        'https://music.youtube.com/');
    final url = MusicAction.parse(request('search','A&B / OPM')).destination;
    expect(url.host,'music.youtube.com');
    expect(url.path,'/search');
    expect(url.queryParameters['q'],'A&B / OPM');
    expect(MusicAction.parse(request('play','M7lc1UVf-VE')).destination.path,
        '/embed/M7lc1UVf-VE');
  });
  test('only HTTPS provider navigation and blank document are permitted', () {
    for(final url in ['https://music.youtube.com/search?q=OPM','https://www.youtube.com/embed/M7lc1UVf-VE','about:blank']) {
      expect(allowedMusicNavigation(url),isTrue);
    }
    for(final url in ['intent://music.youtube.com','vnd.youtube:example','https://music.youtube.com.evil.test/','https://evil@music.youtube.com/','http://music.youtube.com/','https://music.youtube.com:444/']) {
      expect(allowedMusicNavigation(url),isFalse);
    }
  });
  test('only bounded network rules are read from signed package HTML', () {
    const prefix = '<script type="application/json" id="isme-filter-rules">';
    const suffix = '</script>';
    expect(musicFilterRules('$prefix["||ads.example^","@@||allowed.example^"]$suffix'),
        '||ads.example^\n@@||allowed.example^');
    expect(musicFilterRules('$prefix["example##body"]$suffix'),isNull);
    expect(musicFilterRules('$prefix["||ads.example^$suffix'),isNull);
    expect(musicFilterRules('<html></html>'),isNull);
  });
  test('music bridge permits only structured provider actions', () {
    expect(MusicAction.parse(request('browse','')).action,'browse');
    expect(MusicAction.parse(request('search',' OPM ')).value,'OPM');
    expect(MusicAction.parse(request('play','M7lc1UVf-VE')).value,'M7lc1UVf-VE');
    for (final input in [
      request('open','https://evil.test'),
      request('play','https://youtube.com/watch?v=M7lc1UVf-VE'),
      request('search',''),
      request('search',List.filled(161,'x').join()),
      request('browse','https://evil.test'),
      '{}',
    ]) {
      expect(() => MusicAction.parse(input), throwsFormatException);
    }
  });
}

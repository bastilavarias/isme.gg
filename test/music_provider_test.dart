import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/addons/music_provider.dart';

void main() {
  String request(String action,String value) => jsonEncode({'action':action,'value':value});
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

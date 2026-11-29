import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/episode_model.dart';

void main(){
  const e1=DesktopEpisode(1,1,'First','tt1234567:1:1');
  const e2=DesktopEpisode(1,2,'Second','tt1234567:1:2');
  const e3=DesktopEpisode(2,1,'Next season','tt1234567:2:1');
  const special=DesktopEpisode(0,1,'Special','tt1234567:0:1');
  test('advances across seasons using explicit catalog order',(){
    final episodes=[e3,e2,special,e1,e2];
    expect(nextDesktopEpisode(episodes,e1.id)?.id,e2.id);
    expect(nextDesktopEpisode(episodes,e2.id)?.id,e3.id);
    expect(nextDesktopEpisode(episodes,e3.id),isNull);
    expect(nextDesktopEpisode(episodes,special.id),isNull);
    expect(nextDesktopEpisode(episodes,'tt7654321:1:1'),isNull);
  });
}

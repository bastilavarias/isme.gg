import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg/system_notice.dart';

void main(){
  test('announcement accepts only enabled, bounded text',(){
    expect(SystemNotice.parseAnnouncement('{"enabled":true,"message":" Maintenance "}'),'Maintenance');
    expect(SystemNotice.parseAnnouncement('{"enabled":false,"message":"Hidden"}'),isNull);
    expect(SystemNotice.parseAnnouncement('{"enabled":true,"message":42}'),isNull);
    expect(SystemNotice.parseAnnouncement('bad json'),isNull);
    expect(SystemNotice.parseAnnouncement('{"enabled":true,"message":"${List.filled(201,'x').join()}"}'),isNull);
  });
  testWidgets('installed version and anti-resale notice fit mobile width and report works',(tester)async{
    await tester.binding.setSurfaceSize(const Size(320,640));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    var reported=false;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Column(children:[
      const VersionPill(version:'0.5.3'),
      SystemNotice(fetchRemote:false,onReport:()=>reported=true),
    ]))));
    expect(find.text('v0.5.3'),findsOneWidget);
    expect(find.text(SystemNotice.warning),findsOneWidget);
    await tester.tap(find.text('Report seller'));
    expect(reported,isTrue);
    expect(tester.takeException(),isNull);
  });
}

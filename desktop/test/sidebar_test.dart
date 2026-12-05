import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/main.dart';
import 'package:ismegg_desktop/setup_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'widget_test.dart' show FakeCatalog;

void main(){
  testWidgets('expanded sidebar is default and collapse persists across resize',(tester)async{
    SharedPreferences.setMockInitialValues({desktopSetupKey:true,desktopMotionKey:true});
    final prefs=await SharedPreferences.getInstance();
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(1280,800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(DesktopApp(prefs:prefs,catalog:FakeCatalog()));
    await tester.pumpAndSettle();
    expect(find.text('Is isme.gg getting slower?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    final sidebar=find.byKey(const ValueKey('desktop-sidebar'));
    expect(tester.getSize(sidebar).width,224);
    expect(find.descendant(of:sidebar,matching:find.text('Movies')),findsOneWidget);
    await tester.tap(find.byTooltip('Collapse sidebar'));
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width,64);
    expect(prefs.getBool('desktop.sidebarCollapsed'),isTrue);
    await tester.tap(find.byTooltip('Expand sidebar'));
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width,224);
    tester.view.physicalSize=const Size(1041,741);
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width,224);
    expect(tester.takeException(),isNull);
    tester.view.physicalSize=const Size(600,741);
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width,64);
    expect(prefs.getBool('desktop.sidebarCollapsed'),isFalse);
    expect(tester.takeException(),isNull);
  });
}

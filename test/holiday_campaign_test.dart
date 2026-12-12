import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ismegg/holiday/holiday_campaign.dart';
import 'package:ismegg/whats_new/releases/v0_6_1.dart';
import 'package:ismegg/whats_new/whats_new_registry.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('release registers holiday version and code',(){
    expect(whatsNewRegistry['$holidayReleaseVersion+$holidayReleaseCode'],same(buildV061));
  });
  test('every other local calendar day and fixed expiration',(){
    final first=DateTime(2026,12,12,23,59);
    final shown=holidayDay(first);
    expect(holidayDue(first,null),isTrue);
    expect(holidayDue(first,shown),isFalse);
    expect(holidayDue(DateTime(2026,12,13,23,59),shown),isFalse);
    expect(holidayDue(DateTime(2026,12,14),shown),isTrue);
    expect(holidayDue(DateTime(2026,12,20),shown),isTrue);
    expect(holidayDue(DateTime(2026,12,11),null),isFalse);
    expect(holidayDue(DateTime(2027,1,1,23,59),holidayDay(DateTime(2026,12,30))),isTrue);
    expect(holidayDue(DateTime(2027,1,2),null),isFalse);
    expect(holidayDue(DateTime(2027,1,2),shown),isFalse);
    expect(holidayDue(DateTime(2027,12,24),null),isFalse);
    expect(holidayDue(DateTime(2026,12,14),holidayDay(DateTime(2026,12,15))),isFalse);
  });
  test('persisted appearance is installation-wide and startup checked once',()async{
    SharedPreferences.setMockInitialValues({'isme-holiday-2026-seen':true});
    final prefs=await SharedPreferences.getInstance();
    final startup=HolidayStartup();
    expect(startup.begin(),isTrue);
    expect(startup.begin(),isFalse);
    expect(await startup.claim(prefs,DateTime(2026,12,12)),isTrue);
    expect(prefs.getInt(holidayLastShownDayKey),holidayDay(DateTime(2026,12,12)));
    final nextStartup=HolidayStartup();
    expect(nextStartup.begin(),isTrue);
    expect(await nextStartup.claim(prefs,DateTime(2026,12,12,23,59)),isFalse);
    expect(await nextStartup.claim(prefs,DateTime(2026,12,13)),isFalse);
    expect(await HolidayStartup().claim(prefs,DateTime(2026,12,14)),isTrue);
    expect(await HolidayStartup().claim(prefs,DateTime(2027,1,2)),isFalse);
  });
}

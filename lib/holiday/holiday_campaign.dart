import 'package:shared_preferences/shared_preferences.dart';

const holidayLastShownDayKey='isme-holiday-2026-last-shown-day';

// Local calendar days, independent of daylight-saving transitions.
int holidayDay(DateTime now){
  final local=now.toLocal();
  return DateTime.utc(local.year,local.month,local.day)
      .millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
}

bool holidayActive(DateTime now){
  final day=holidayDay(now);
  return day>=holidayDay(DateTime(2026,12,12)) &&
      day<holidayDay(DateTime(2027,1,2));
}

bool holidayDue(DateTime now,int? lastShownDay)=>
    holidayActive(now)&&(lastShownDay==null||holidayDay(now)-lastShownDay>=2);

/// One opportunity per process startup, shared across all profiles.
/// Persist before presenting so force-closing cannot bypass the cooldown.
class HolidayStartup {
  bool _checked=false;

  bool begin(){
    if(_checked)return false;
    _checked=true;
    return true;
  }

  Future<bool> claim(SharedPreferences prefs,DateTime now) async {
    if(!holidayDue(now,prefs.getInt(holidayLastShownDayKey)))return false;
    return prefs.setInt(holidayLastShownDayKey,holidayDay(now));
  }
}

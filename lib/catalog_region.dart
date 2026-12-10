import 'package:shared_preferences/shared_preferences.dart';

/// Catalog organization, independent of provider availability and playback.
/// Locale is a one-time suggestion, never geolocation or a restriction.
class CatalogRegion {
  static const preferenceKey='isme-catalog-region-v1';
  static const labels={
    'GLOBAL':'Global','PH':'Philippines','US':'United States',
    'GB':'United Kingdom','KR':'South Korea','JP':'Japan',
    'IN':'India','ID':'Indonesia','BR':'Brazil',
  };
  static bool supported(String? code)=>labels.containsKey(code);
  static String suggestion(String? localeCountry){
    final code=localeCountry?.trim().toUpperCase();
    return supported(code)?code!:'GLOBAL';
  }
  static String current(SharedPreferences prefs,{String? localeCountry}){
    final saved=prefs.getString(preferenceKey);
    return supported(saved)?saved!:suggestion(localeCountry);
  }
  static Future<void> choose(SharedPreferences prefs,String code)async{
    if(!supported(code))throw ArgumentError.value(code,'code','Unsupported catalog region');
    if(!await prefs.setString(preferenceKey,code)){
      throw StateError('Unable to save catalog region');
    }
  }
}

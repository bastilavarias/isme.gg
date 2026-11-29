import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Preview builds never check for updates. Stable desktop releases use a
/// separate tag namespace so Android APK releases cannot be offered on Windows.
class DesktopRelease {
  const DesktopRelease(this.version,this.url);
  final String version;
  final Uri url;
}
abstract final class DesktopUpdates {
  static const version=String.fromEnvironment('ISME_DESKTOP_VERSION',defaultValue:'0.1.0');
  static const publicBuild=!kDebugMode&&bool.fromEnvironment('ISME_DESKTOP_PUBLIC_BUILD');
  static List<int>? parseVersion(String value){
    final match=RegExp(r'^([0-9]{1,5})\.([0-9]{1,5})\.([0-9]{1,5})$').firstMatch(value);
    return match==null?null:[for(var i=1;i<=3;i++)int.parse(match[i]!)];
  }
  static int compare(List<int> a,List<int> b){
    for(var i=0;i<3;i++){final result=a[i].compareTo(b[i]);if(result!=0)return result;}
    return 0;
  }
  static DesktopRelease? select(List<dynamic> rows,String current){
    final installed=parseVersion(current);
    if(installed==null)return null;
    DesktopRelease? best;
    for(final row in rows){
      if(row is! Map||row['draft']!=false||row['prerelease']!=false)continue;
      final tag=row['tag_name']?.toString()??'';
      if(!tag.startsWith('desktop-v'))continue;
      final value=tag.substring(9),parsed=parseVersion(value);
      if(parsed==null||compare(parsed,installed)<=0)continue;
      final assets=row['assets'];
      if(assets is! List||!assets.any((a)=>a is Map&&a['name']=='ismegg-desktop-setup.exe'))continue;
      if(best!=null&&compare(parsed,parseVersion(best.version)!)<=0)continue;
      best=DesktopRelease(value,Uri.https('github.com','/bastilavarias/isme.gg/releases/tag/$tag'));
    }
    return best;
  }
  static Future<DesktopRelease?> check({http.Client? client})async{
    if(!publicBuild)return null;
    final own=client==null;
    final api=client??http.Client();
    try{
      final response=await api.get(Uri.https('api.github.com','/repos/bastilavarias/isme.gg/releases',
        {'per_page':'30'}),headers:{'Accept':'application/vnd.github+json'}).timeout(const Duration(seconds:12));
      if(response.statusCode!=200||response.bodyBytes.length>3*1024*1024)throw StateError('Update check unavailable');
      final data=jsonDecode(response.body);
      if(data is! List)throw StateError('Invalid release response');
      return select(data,version);
    }finally{if(own)api.close();}
  }
}

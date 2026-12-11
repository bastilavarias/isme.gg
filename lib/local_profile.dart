import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'catalog_region.dart';

/// One local profile. Never serialized to metadata or presence requests.
class LocalProfile {
  static const key='isme-local-profile-v1';
  static const pendingKey='isme-local-profile-setup-pending-v1';
  static bool pending(SharedPreferences prefs)=>prefs.getBool(pendingKey)==true&&read(prefs)==null;
  static Future<void> markPending(SharedPreferences prefs)async{
    if(read(prefs)==null&&!await prefs.setBool(pendingKey,true))throw StateError('Unable to save setup state');
  }
  static const avatars={
    'isme':'Isme','latte':'Latte','mocha':'Mocha','milo':'Blythe',
    'cat-1':'Cleo','cat-2':'Luna','cat-3':'Pepper','cat-4':'Mochi',
    'pixel-1':'Nova','pixel-2':'Kai','pixel-3':'Rin','pixel-4':'Alex',
  };
  static const avatarGroups={
    'Dogs':['isme','latte','mocha','milo'],
    'Cats':['cat-1','cat-2','cat-3','cat-4'],
    'Pixel Art':['pixel-1','pixel-2','pixel-3','pixel-4'],
  };
  static String groupFor(String id)=>avatarGroups.entries.firstWhere(
    (entry)=>entry.value.contains(id),orElse:()=>avatarGroups.entries.first).key;
  final String id,name,avatar;
  const LocalProfile({required this.id,required this.name,required this.avatar});
  static String cleanName(String value){
    final safe=value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'),' ').trim();
    return safe.isEmpty?'Guest':String.fromCharCodes(safe.runes.take(24));
  }
  static LocalProfile? read(SharedPreferences prefs){
    try{
      final row=jsonDecode(prefs.getString(key)??'null');
      if(row is! Map||row['id'] is! String||!(row['id'] as String).startsWith('local-')||
          row['name'] is! String||!avatars.containsKey(row['avatar']))return null;
      return LocalProfile(id:row['id'] as String,name:cleanName(row['name'] as String),avatar:row['avatar'] as String);
    }catch(_){return null;}
  }
  static LocalProfile draft(SharedPreferences prefs)=>read(prefs)??const LocalProfile(id:'',name:'Guest',avatar:'isme');
  static bool hasLegacyPrefs(SharedPreferences prefs)=>prefs.getKeys().any((key)=>
    key.startsWith('desktop.')||key=='isme-whats-new-acknowledged-code'||
    key=='watch-v1'||key=='bookmarks-v1'||key=='isme-provider-country'||
    key=='isme-experimental-native-direct'||key=='isme-mobile-searches');

  static Future<LocalProfile> save(SharedPreferences prefs,{required String name,required String avatar,required String region})async{
    if(!avatars.containsKey(avatar)||!CatalogRegion.supported(region))throw ArgumentError('Invalid local profile');
    final existing=read(prefs);
    final random=Random.secure();
    final id=existing?.id??'local-${List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join()}';
    final profile=LocalProfile(id:id,name:cleanName(name),avatar:avatar);
    await CatalogRegion.choose(prefs,region);
    // A valid stored profile doubles as the completion flag. Write it last.
    if(!await prefs.setString(key,jsonEncode({'id':id,'name':profile.name,'avatar':avatar}))){
      throw StateError('Unable to save local profile');
    }
    // The valid profile is authoritative even if cleanup of the pending marker fails.
    try{await prefs.remove(pendingKey);}catch(_){}
    return profile;
  }
}

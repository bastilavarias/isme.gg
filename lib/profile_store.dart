import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'local_profile.dart';
import 'catalog_region.dart';
import 'app_preferences.dart';

/// Local-only identity registry. The v2 marker deliberately starts a new library
/// once on upgrade; subsequent launches must never reset the registry.
class ProfileStore {
  static const registryKey='isme-profiles-v2';
  static const initializedKey='isme-profiles-v2-initialized';
  static const limit=5;
  final SharedPreferences prefs;
  ProfileStore(this.prefs);
  static bool validId(String id)=>RegExp(r'^local-[a-f0-9]{32}$').hasMatch(id);
  Future<void> initialize()async{
    if(prefs.getBool(initializedKey)==true)return;
    // Only obsolete app-owned preference namespaces. Device settings, exported
    // media, update acknowledgments and download files are not reset here.
    for(final key in prefs.getKeys().where((k)=>k==LocalProfile.key||
      k==LocalProfile.pendingKey||k=='watch-v1'||k=='bookmarks-v1'||
      k=='isme-mobile-searches'||k==CatalogRegion.preferenceKey||
      k.startsWith('isme-metadata-home-v2:')||k=='desktop.saved.v1'||
      k=='desktop.watched.v1'||k.startsWith('desktop.resume.')||
      k.startsWith('desktop.duration.')||k.startsWith('desktop.lastEpisode.')).toList()){
      if(!await prefs.remove(key))throw StateError('Could not initialize profiles');
    }
    if(!await prefs.setBool(initializedKey,true))throw StateError('Could not initialize profiles');
  }
  List<LocalProfile> get profiles{
    final raw=prefs.getString(registryKey);
    if(raw==null)return [];
    final rows=jsonDecode(raw);
    if(rows is! List)throw const FormatException('Invalid profile registry');
    final result=<LocalProfile>[];
    for(final row in rows){
      if(row is! Map||row['id'] is! String||!validId(row['id'] as String)||
          row['name'] is! String||!LocalProfile.avatars.containsKey(row['avatar'])){
        throw const FormatException('Invalid local profile');
      }
      result.add(LocalProfile(id:row['id'] as String,name:LocalProfile.cleanName(row['name'] as String),avatar:row['avatar'] as String));
    }
    if(result.length>limit||result.map((p)=>p.id).toSet().length!=result.length)throw const FormatException('Invalid profile registry');
    return result;
  }
  Future<void> _save(List<LocalProfile> rows)async{
    if(!await prefs.setString(registryKey,jsonEncode([for(final p in rows){'id':p.id,'name':p.name,'avatar':p.avatar}]))){
      throw StateError('Could not save profiles');
    }
  }
  Future<LocalProfile> create(String name,String avatar,String region)async{
    final rows=profiles;
    if(rows.length>=limit||!LocalProfile.avatars.containsKey(avatar)||!CatalogRegion.supported(region))throw ArgumentError('Invalid profile');
    final random=Random.secure();
    final id='local-${List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join()}';
    final profile=LocalProfile(id:id,name:LocalProfile.cleanName(name),avatar:avatar);
    final scoped=ProfilePreferences(this,id);
    await CatalogRegion.choose(scoped,region);
    await scoped.markRecovery(DateTime.now());
    await _save([...rows,profile]);
    return profile;
  }
  Future<void> edit(String id,String name,String avatar)async{
    final rows=profiles;
    if(!LocalProfile.avatars.containsKey(avatar)||!rows.any((p)=>p.id==id))throw ArgumentError('Invalid profile');
    await _save([for(final p in rows)p.id==id?LocalProfile(id:id,name:LocalProfile.cleanName(name),avatar:avatar):p]);
  }
  Future<void> delete(String id)async{
    final rows=profiles;
    if(rows.length<=1||!rows.any((p)=>p.id==id))throw StateError('Keep at least one profile');
    await ProfilePreferences(this,id).clearPersonal(includeRegion:true);
    await prefs.remove(ProfilePreferences.recoveryKey(id));
    await _save(rows.where((p)=>p.id!=id).toList());
  }
}

/// Capture the immutable profile ID in every preference operation. Device
/// settings, metadata cache and physical downloads remain deliberately shared.
class ProfilePreferences implements SharedPreferences {
  final ProfileStore store;
  final String profileId;
  final VoidCallback? onSwitch;
  final Future<void> Function()? onReset;
  bool _retired=false;
  void retire()=>_retired=true;
  bool _writable(String key)=>!_retired||!_personal(key);
  ProfilePreferences(this.store,this.profileId,{this.onSwitch,this.onReset});
  SharedPreferences get base=>store.prefs;
  String get prefix=>'isme-profile-v2:$profileId:';
  static String recoveryKey(String id)=>'isme-profile-recovery-v2:$id';
  static const personalKeys={
    CatalogRegion.preferenceKey,'isme-mobile-searches','watch-v1','bookmarks-v1',
    AppPreferences.autoplayKey,AppPreferences.subtitleLanguageKey,
    AppPreferences.subtitleSizeKey,AppPreferences.audioLanguageKey,
    'desktop.autoplayNext','desktop.subtitleLanguage','desktop.subtitleSize',
  };
  static bool _personal(String key)=>personalKeys.contains(key)||key.startsWith('isme-metadata-home-v2:');
  String _key(String key)=>_personal(key)?'$prefix$key':key;
  LocalProfile? get identity=>store.profiles.where((p)=>p.id==profileId).firstOrNull;
  @override Object? get(String key){
    if(key==LocalProfile.key){
      final p=identity;
      return p==null?null:jsonEncode({'id':p.id,'name':p.name,'avatar':p.avatar});
    }
    return base.get(_key(key));
  }
  @override String? getString(String key)=>get(key) as String?;
  @override bool? getBool(String key)=>get(key) as bool?;
  @override int? getInt(String key)=>get(key) as int?;
  @override double? getDouble(String key)=>get(key) as double?;
  @override List<String>? getStringList(String key)=>(get(key) as List?)?.cast<String>().toList();
  @override bool containsKey(String key)=>get(key)!=null;
  @override Set<String> getKeys()=>{for(final key in base.getKeys())if(!key.startsWith('isme-profile-v2:')&&!_personal(key))key,
    for(final key in base.getKeys())if(key.startsWith(prefix))key.substring(prefix.length),if(identity!=null)LocalProfile.key};
  @override Future<bool> setString(String key,String value)async{
    if(!_writable(key)||(_retired&&key==LocalProfile.key))return false;
    if(key==LocalProfile.key){
      final row=jsonDecode(value) as Map;
      if(row['id']!=profileId)throw StateError('Profile identity mismatch');
      await store.edit(profileId,row['name'] as String,row['avatar'] as String);
      return true;
    }
    return base.setString(_key(key),value);
  }
  @override Future<bool> setBool(String key,bool value)=>_writable(key)?base.setBool(_key(key),value):Future.value(false);
  @override Future<bool> setInt(String key,int value)=>_writable(key)?base.setInt(_key(key),value):Future.value(false);
  @override Future<bool> setDouble(String key,double value)=>_writable(key)?base.setDouble(_key(key),value):Future.value(false);
  @override Future<bool> setStringList(String key,List<String> value)=>_writable(key)?base.setStringList(_key(key),value):Future.value(false);
  @override Future<bool> remove(String key)=>key==LocalProfile.key||!_writable(key)?Future.value(false):base.remove(_key(key));
  @override Future<void> reload()=>base.reload();
  @override Future<bool> commit()=>Future.value(true);
  @override Future<bool> clear()async{await clearPersonal();return true;}
  Future<void> clearPersonal({bool includeRegion=false})async{
    for(final key in base.getKeys().where((k)=>k.startsWith(prefix)).toList()){
      if(!includeRegion&&key==_key(CatalogRegion.preferenceKey))continue;
      if(!await base.remove(key))throw StateError('Could not clear profile data');
    }
  }
  Future<void> clearTemporary()async{
    for(final key in base.getKeys().where((k)=>k.startsWith('${prefix}isme-metadata-home-v2:')).toList()){
      if(!await base.remove(key))throw StateError('Could not clear temporary profile data');
    }
  }
  bool recoveryDue(DateTime now){
    final saved=base.getInt(recoveryKey(profileId));
    if(saved==null)return false;
    final age=now.millisecondsSinceEpoch-saved;
    return age>=const Duration(days:3).inMilliseconds;
  }
  Future<void> markRecovery(DateTime now)async{
    if(!await base.setInt(recoveryKey(profileId),now.millisecondsSinceEpoch))throw StateError('Could not save recovery timestamp');
  }
}

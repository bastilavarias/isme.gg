import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// SQLite is the production library authority. Legacy preferences are retained
/// as a migration backup and used only by injected test/legacy adapters.
class DesktopLibrary {
  DesktopLibrary.legacy(this._prefs):_db=null,_values={},existedBeforeOpen=false,_profileId=null;
  DesktopLibrary._(this._prefs,this._db,this._values,this.existedBeforeOpen,this._profileId);
  final String? _profileId;
  bool _retired=false;
  static bool shared(String key)=>key.startsWith('desktop.metadata.v1.');
  String _storedKey(String key)=>_profileId==null||shared(key)?key:'profile:$_profileId:$key';
  final bool existedBeforeOpen;
  final SharedPreferences _prefs;
  final Database? _db;
  final Map<String,Object?> _values;
  Future<void> _tail=Future.value();
  static const _marker='migration.preferences.v1';
  static bool owns(String key)=>key=='desktop.saved.v1'||key=='desktop.watched.v1'||
    key.startsWith('desktop.resume.')||key.startsWith('desktop.duration.')||
    key.startsWith('desktop.lastEpisode.')||key.startsWith('desktop.metadata.v1.');

  static Future<void> initialize(SharedPreferences prefs)async{
    final library=await open(prefs,profileId:'local-00000000000000000000000000000000');
    await library.close();
  }
  static Future<DesktopLibrary> open(SharedPreferences prefs,{DatabaseFactory? factory,String? path,String? profileId})async{
    if(profileId!=null&&!RegExp(r'^local-[a-f0-9]{32}$').hasMatch(profileId))throw ArgumentError('Invalid profile ID');
    sqfliteFfiInit();
    if(path==null){
      final support=await getApplicationSupportDirectory();
      final dir=Directory('${support.path}${Platform.pathSeparator}library');
      await dir.create(recursive:true);
      path='${dir.path}${Platform.pathSeparator}ismegg.sqlite3';
    }
    final existed=await File(path).exists();
    final db=await (factory??databaseFactoryFfi).openDatabase(path,
      options:OpenDatabaseOptions(version:profileId==null?1:2,singleInstance:profileId==null,onCreate:(db,_)async{
        await db.execute('CREATE TABLE library (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)');
      },onUpgrade:(db,oldVersion,newVersion)async{
        if(oldVersion<2&&newVersion>=2)await db.delete('library');
      }));
    try{
      if(profileId==null)await db.transaction((txn)async{
        final migrated=await txn.query('library',where:'key = ?',whereArgs:[_marker],limit:1);
        if(migrated.isNotEmpty)return;
        // Insert only missing keys, so recovery cannot overwrite existing rows.
        for(final key in prefs.getKeys().where(owns)){
          final value=prefs.get(key);
          if(value!=null)await txn.insert('library',{'key':key,'value':jsonEncode(value)},
            conflictAlgorithm:ConflictAlgorithm.ignore);
        }
        await txn.insert('library',{'key':_marker,'value':'true'});
      });
      final values=<String,Object?>{};
      for(final row in await db.query('library')){
        final stored=row['key'] as String;
        final prefix='profile:$profileId:';
        final key=profileId==null||shared(stored)?stored:stored.startsWith(prefix)?stored.substring(prefix.length):'';
        if(owns(key))values[key]=jsonDecode(row['value'] as String);
      }
      return DesktopLibrary._(prefs,db,values,existed,profileId);
    }catch(_){await db.close();rethrow;}
  }
  Object? get(String key)=>_db==null?_prefs.get(key):_values[key];
  int? getInt(String key){final value=get(key);return value is int?value:null;}
  String? getString(String key){final value=get(key);return value is String?value:null;}
  List<String>? getStringList(String key){
    final value=get(key);return value is List?value.whereType<String>().toList():null;
  }
  Set<String> getKeys()=>_db==null?_prefs.getKeys().where(owns).toSet():_values.keys.toSet();
  Future<void> apply(Map<String,Object?> changes){
    if(_retired)return Future.value();
    final updates=Map<String,Object?>.of(changes);
    if(updates.keys.any((k)=>!owns(k)))return Future.error(ArgumentError('Invalid library key'));
    final task=_tail.then((_)async{
      final db=_db;
      if(db!=null){
        await db.transaction((txn)async{
          for(final entry in updates.entries){
            if(entry.value==null){await txn.delete('library',where:'key = ?',whereArgs:[_storedKey(entry.key)]);}
            else{await txn.insert('library',{'key':_storedKey(entry.key),'value':jsonEncode(entry.value)},
              conflictAlgorithm:ConflictAlgorithm.replace);}
          }
        });
        for(final entry in updates.entries){
          if(entry.value==null){_values.remove(entry.key);}else{_values[entry.key]=entry.value;}
        }
      }else{
        for(final entry in updates.entries){
          final value=entry.value;
          final ok=switch(value){
            null=>await _prefs.remove(entry.key),
            int v=>await _prefs.setInt(entry.key,v),
            String v=>await _prefs.setString(entry.key,v),
            List<String> v=>await _prefs.setStringList(entry.key,v),
            _=>throw ArgumentError('Unsupported library value'),
          };
          if(!ok)throw StateError('Library preference write failed');
        }
      }
    });
    _tail=task.then<void>((_){},onError:(Object _,StackTrace __){});
    return task;
  }
  Future<void> flush()async{await _tail;}
  Future<void> clearProfile()async{
    final id=_profileId;
    if(id==null)throw StateError('Profile required');
    _retired=true;
    await _tail;
    final db=_db!;
    await db.transaction((txn)=>txn.delete('library',where:'key LIKE ?',whereArgs:['profile:$id:%']));
    _values.removeWhere((key,_)=>!shared(key));
  }
  Future<void> close()async{_retired=true;await _tail;await _db?.close();}
}

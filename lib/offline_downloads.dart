import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'engine.dart';

enum OfflineStatus { queued, resolving, downloading, paused, failed, complete }

/// Raw engine source label and immutable source key. No synthetic quality
/// categories or rank-based identity.
class OfflineSource {
  final String key,name;
  const OfflineSource(this.key,this.name);
  static OfflineSource? fromJson(Object? value){
    if(value is! Map)return null;
    final key=value['downloadKey'],name=value['name'];
    if(key is! String||name is! String||!RegExp(r'^[a-f0-9]{40}:(?:-1|[0-9]{1,10})$').hasMatch(key))return null;
    return OfflineSource(key,name);
  }
  Map<String,String> toJson()=>{'downloadKey':key,'name':name};
  static List<OfflineSource> list(Object? rows)=>rows is List?
    rows.map(fromJson).whereType<OfflineSource>().toList():[];
}
typedef OfflineSelections=Map<(String,String),OfflineSource>;

class OfflineReady {
  final String identity, extension;
  final int bytes, availableBytes;
  final OfflineSource? source;
  final String fileName;
  const OfflineReady(this.identity, this.extension, this.bytes, this.availableBytes,{this.source,this.fileName=''});
}

/// Transfer adapter owns an independent, authenticated local media session.
/// The bytes returned by read must already have been verified by the engine.
abstract interface class OfflineTransfer {
  Future<OfflineReady> open(Movie movie, String episode);
  Future<Uint8List> read(int start, int end, int total);
  Future<int> available();
  Future<void> close();
}

abstract interface class SelectableOfflineTransfer implements OfflineTransfer {
  Future<OfflineReady> openSelected(Movie movie,String episode,{OfflineSource? source,String identity=''});
}

class OfflineException implements Exception {
  final String message;
  const OfflineException(this.message);
  @override String toString() => message;
}

/// Platform-owned publication of completed, verified files. Partial bytes
/// always remain private. The returned locator is committed before cleanup.
abstract interface class OfflinePublication {
  Future<String> publish(OfflineJob job,File file);
  Future<bool> readable(OfflineJob job);
  Future<void> delete(OfflineJob job);
}
String offlineFileName(OfflineJob job){
  var name=job.fileName.isNotEmpty?job.fileName:job.movie.title;
  name=name.split(RegExp(r'[/\\]')).last.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'),'_').trim();
  if(name.toLowerCase().endsWith('.'+job.extension))name=name.substring(0,name.length-job.extension.length-1);
  name=name.replaceAll(RegExp(r'[. ]+$'),'');
  if(name.isEmpty||name=='.'||name=='..')name='Video';
  if(RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',caseSensitive:false).hasMatch(name))name='_$name';
  if(name.runes.length>100)name=String.fromCharCodes(name.runes.take(100));
  return '$name.${job.extension}';
}
class OfflineJob {
  final String id, episode;
  final Movie movie;
  OfflineStatus status;
  OfflineSource? source;
  String identity='', extension='', digest='', error='', fileName='', published='';
  bool publishing=false;
  int total=0, received=0;
  double speed=0;
  OfflineJob(this.id, this.movie, this.episode, {this.status=OfflineStatus.queued,this.source});
  double? get progress => total>0 ? (received/total).clamp(0.0,1.0).toDouble() : null;
  Map<String,dynamic> toJson()=>{'id':id,'movie':movie.toJson(),'episode':episode,
    'status':status.name,'identity':identity,'extension':extension,'digest':digest,'total':total,
    if(source!=null)'source':source!.toJson(),if(fileName.isNotEmpty)'fileName':fileName,
    if(published.isNotEmpty)'published':published};
  static OfflineJob fromJson(Map<String,dynamic> row){
    final id=row['id'] as String;
    if(!RegExp(r'^[a-f0-9]{32}$').hasMatch(id))throw const FormatException('Invalid download record');
    final job=OfflineJob(id,Movie.fromJson(row['movie'] as Map<String,dynamic>),row['episode'] as String? ?? '',
      status:OfflineStatus.paused);
    job.source=OfflineSource.fromJson(row['source']);
    job.identity=row['identity'] as String? ?? '';
    job.extension=row['extension'] as String? ?? '';
    job.digest=row['digest'] as String? ?? '';
    job.fileName=row['fileName'] as String? ?? '';
    job.published=row['published'] as String? ?? '';
    job.total=row['total'] as int? ?? 0;
    if(job.total<0||job.total>OfflineDownloads.maxFileBytes||
        (job.extension.isNotEmpty&&!OfflineDownloads.validExtension(job.extension))) {
      throw const FormatException('Invalid download metadata');
    }
    return job;
  }
}

/// Shared UI contract. Android's service-backed implementation never writes
/// the manifest from the visible Flutter engine; desktop uses the local queue.
abstract class OfflineLibrary extends ChangeNotifier {
  List<OfflineJob> get jobs;
  OfflineJob? get active;
  bool get wifiOnly;
  bool get mobile;
  int get usedBytes;
  bool busy(OfflineJob job);
  bool contains(Movie movie,String episode);
  bool get supportsSources=>false;
  bool get supportsPublication=>false;
  Future<void> publish(OfflineJob job)async{}
  Future<List<OfflineSource>> sources(Movie movie,String episode)async=>[];
  FutureOr<void> enqueue(Movie movie,{String episode='',OfflineSource? source});
  FutureOr<int> enqueueBatch(Iterable<(Movie,String)> items,{OfflineSelections selections=const {}});
  FutureOr<void> setWifiOnly(bool value);
  FutureOr<void> pause(OfflineJob job);
  FutureOr<void> resume(OfflineJob job);
  FutureOr<void> pauseAll();
  FutureOr<void> resumeAll();
  FutureOr<void> remove(OfflineJob job);
  Future<String?> playablePath(OfflineJob job);
}

class OfflineDownloads extends OfflineLibrary {
  static const maxFileBytes=7*1024*1024*1024;
  static const blockBytes=512*1024;
  final Directory root;
  final OfflineTransfer Function() transfer;
  final OfflinePublication? publication;
  final Future<List<OfflineSource>> Function(Movie,String)? lookupSources;
  final Future<bool> Function()? wifi;
  final Future<void> Function()? beginQueue,endQueue;
  final VoidCallback? onDispose;
  final List<OfflineJob> _jobs=[];
  bool _wifiOnly=true, _disposed=false, _running=false, _suspended=false;
  OfflineJob? _active;
  OfflineTransfer? _session;
  Future<void>? _closing;
  final Set<String> _deletePending={};
  OfflineDownloads(this.root,{required this.transfer,this.wifi,this.beginQueue,this.endQueue,this.onDispose,this.lookupSources,this.publication}){
    _rejectLink(root.path);
    root.createSync(recursive:true);
    _restore();
  }
  @override bool get supportsPublication=>publication!=null;
  Future<void> migrateCompleted()async{
    if(publication==null)return;
    for(final job in List<OfflineJob>.of(_jobs)){
      if(_disposed)break;
      if(job.status==OfflineStatus.complete){
        try{await publish(job);}catch(_){/* Retain original; manual retry available. */}
      }
    }
  }
  @override Future<void> publish(OfflineJob job)async{
    final target=publication;
    if(target==null||_disposed||!_jobs.contains(job)||job.status!=OfflineStatus.complete||job.publishing)return;
    job.publishing=true;job.error='';_notify();
    try{
      final file=_complete(job);
      var alreadyPublished=false;
      if(job.published.isNotEmpty){try{alreadyPublished=await target.readable(job);}catch(_){}}
      if(alreadyPublished){
        if(file.existsSync())file.deleteSync();
        return;
      }
      if(!await file.exists()||await file.length()!=job.total)throw const OfflineException('Local file missing.');
      final locator=await target.publish(job,file);
      final previous=job.published;job.published=locator;
      try{_persist();}catch(_){job.published=previous;rethrow;}
      // Never remove the private copy until the published locator is durable.
      try{await file.delete();}catch(_){/* Retry cleanup on next startup. */}
    }catch(error){
      job.error=error is OfflineException?error.message:'Could not save completed video to shared storage.';
      rethrow;
    }finally{job.publishing=false;_notify();}
  }
  List<OfflineJob> get jobs=>List.unmodifiable(_jobs);
  OfflineJob? get active=>_active;
  bool get wifiOnly=>_wifiOnly;
  bool get mobile=>wifi!=null;
  int get usedBytes=>_jobs.fold(0,(n,j)=>n+j.received);
  static bool validExtension(String value)=>const ['mp4','m4v','webm','mkv','mov'].contains(value);
  static void _rejectLink(String path) {
    if (FileSystemEntity.typeSync(path, followLinks: false) == FileSystemEntityType.link) {
      throw const OfflineException('Linked files or folders cannot be used for offline storage.');
    }
  }
  String _path(String name) {
    _rejectLink(root.path);
    final path = root.path + Platform.pathSeparator + name;
    _rejectLink(path);
    return path;
  }
  File _partial(OfflineJob job)=>File(_path(job.id+'.part'));
  File _complete(OfflineJob job)=>File(_path(job.id+'.'+job.extension));
  File get _manifest=>File(_path('downloads.json'));
  void _restore(){
    if(!_manifest.existsSync())return;
    final decoded=jsonDecode(_manifest.readAsStringSync()) as Map<String,dynamic>;
    _wifiOnly=decoded['wifiOnly']!=false;
    final seen=<String>{};
    for(final row in (decoded['jobs'] as List).whereType<Map<String,dynamic>>()){
      try{
        final job=OfflineJob.fromJson(row);
        if(!seen.add(job.id))continue;
        if(job.extension.isNotEmpty&&job.total>0&&job.identity.isNotEmpty&&RegExp(r'^[a-f0-9]{64}$').hasMatch(job.digest)&&
          ((publication!=null&&job.published.isNotEmpty)||(_complete(job).existsSync()&&_complete(job).lengthSync()==job.total))){
          job.status=OfflineStatus.complete;job.received=job.total;
        }else{
          job.received=_partial(job).existsSync()?_partial(job).lengthSync():0;
          if(job.received>job.total||job.received>0&&job.identity.isEmpty){
            job.status=OfflineStatus.failed;job.error='Partial file needs to be deleted before retrying.';
          }
        }
        _jobs.add(job);
      }catch(_){/* Preserve unknown files for manual recovery; never bulk-delete. */}
    }
  }
  void _save(){
    final temp=File(_path('downloads.json.next'));
    temp.writeAsStringSync(jsonEncode({'wifiOnly':_wifiOnly,'jobs':_jobs.map((j)=>j.toJson()).toList()}),flush:true);
    temp.renameSync(_manifest.path);
  }
  void _notify(){if(!_disposed)notifyListeners();}
  void _persist(){_save();_notify();}
  void setWifiOnly(bool value) {
    final previous = _wifiOnly;
    _wifiOnly = value;
    try {
      _persist();
    } catch (_) {
      _wifiOnly = previous;
      rethrow;
    }
  }
  void suspend(){
    _suspended=true;
    for(final job in _jobs.where((j)=>j.status==OfflineStatus.queued).toList())job.status=OfflineStatus.paused;
    if(_active!=null)pause(_active!);else {try{_persist();}catch(_){_notify();}}
  }
  void foreground(){_suspended=false;}
  bool busy(OfflineJob job)=>identical(job,_active);
  bool contains(Movie movie,String episode)=>_jobs.any((j)=>j.movie.id==movie.id&&j.episode==episode);
  @override bool get supportsSources=>lookupSources!=null;
  @override Future<List<OfflineSource>> sources(Movie movie,String episode)async=>
    lookupSources==null?[]:await lookupSources!(movie,episode);
  void enqueue(Movie movie,{String episode='',OfflineSource? source})=>enqueueBatch([(movie,episode)],
    selections:{if(source!=null)(movie.id,episode):source});
  int enqueueBatch(Iterable<(Movie,String)> items,{OfflineSelections selections=const {}}){
    if(_disposed)return 0;
    final seen=<(String,String)>{for(final job in _jobs)(job.movie.id,job.episode)};
    final pending=items.where((item)=>seen.add((item.$1.id,item.$2))).toList();
    if(pending.isEmpty)return 0;
    if(_jobs.length+pending.length>100)throw const OfflineException('Download library is full.');
    final random=Random.secure();
    final added=[
      for(final item in pending) OfflineJob(
        List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join(),
        item.$1,item.$2,status:_suspended?OfflineStatus.paused:OfflineStatus.queued,
        source:selections[(item.$1.id,item.$2)])
    ];
    _jobs.addAll(added);
    try{_persist();}catch(_){_jobs.removeWhere(added.contains);rethrow;}
    unawaited(_pump());
    return added.length;
  }
  void pauseAll(){
    if(_disposed)return;
    final changed=_jobs.where((j)=>j.status==OfflineStatus.queued||
      j.status==OfflineStatus.resolving||j.status==OfflineStatus.downloading).toList();
    for(final job in changed){job.status=OfflineStatus.paused;job.speed=0;}
    // Pause must take effect even if storage is temporarily unavailable.
    if(_active!=null&&changed.contains(_active))_abort();
    try{_persist();}catch(_){for(final job in changed)job.error='Could not save download state.';_notify();}
  }
  void resumeAll(){
    if(_disposed||_suspended)return;
    final changed=_jobs.where((j)=>!busy(j)&&(j.status==OfflineStatus.paused||j.status==OfflineStatus.failed)).toList();
    final previous=[for(final job in changed)(job.status,job.error)];
    for(final job in changed){job.status=OfflineStatus.queued;job.error='';}
    try{_persist();}catch(_){
      for(var i=0;i<changed.length;i++){changed[i].status=previous[i].$1;changed[i].error=previous[i].$2;}
      rethrow;
    }
    unawaited(_pump());
  }
  void resume(OfflineJob job){
    if(_disposed||_suspended||busy(job)||!_jobs.contains(job)||job.status==OfflineStatus.complete)return;
    final previous = job.status;
    final previousError = job.error;
    job.status = OfflineStatus.queued;
    job.error = '';
    try {
      _persist();
    } catch (_) {
      job.status = previous;
      job.error = previousError;
      rethrow;
    }
    unawaited(_pump());
  }
  void pause(OfflineJob job){
    if(!_jobs.contains(job)||job.status==OfflineStatus.complete)return;
    job.status=OfflineStatus.paused;job.speed=0;
    if(busy(job))_abort();
    try{_persist();}catch(_){job.error='Could not save download state.';_notify();}
  }
  Future<void> remove(OfflineJob job)async{
    if(!_jobs.contains(job))return;
    if(job.publishing)throw const OfflineException('Saving file. Try again when finished.');
    if(job.published.isNotEmpty&&publication!=null){await _removePublished(job);return;}
    if(busy(job)){_deletePending.add(job.id);pause(job);return;}
    _remove(job);_persist();
  }
  Future<void> _removePublished(OfflineJob job)async{
    job.publishing=true;_notify();
    try{await publication!.delete(job);_remove(job);_persist();}
    finally{job.publishing=false;_notify();}
  }
  void _remove(OfflineJob job){
    for(final file in [_partial(job),if(job.extension.isNotEmpty)_complete(job)]){
      if(file.existsSync())file.deleteSync();
    }
    _jobs.remove(job);
  }
  Future<String?> playablePath(OfflineJob job)async{
    if(job.status!=OfflineStatus.complete||!validExtension(job.extension)||job.publishing)return null;
    if(job.published.isNotEmpty&&publication!=null){
      try{if(await publication!.readable(job)&&_jobs.contains(job))return job.published;}catch(_){}
    }
    try{
      final file=_complete(job);
      if(!await file.exists()||await file.length()!=job.total)return null;
      final hash=(await sha256.bind(file.openRead()).first).toString();
      return hash==job.digest&&_jobs.contains(job)?file.path:null;
    }catch(_){return null;}
  }
  void _abort(){
    final session=_session;
    if(session!=null)_closing??=session.close().catchError((Object _){});
  }
  bool _current(OfflineJob job)=>!_disposed&&!_suspended&&identical(_active,job)&&
      (job.status==OfflineStatus.resolving||job.status==OfflineStatus.downloading);
  Future<void> _wifiCheck()async{
    if(_wifiOnly&&wifi!=null&&!await wifi!())throw const OfflineException('Waiting for Wi-Fi or Ethernet. Reconnect or change the setting.');
  }
  Future<void> _verifyPartial(OfflineJob job, OfflineTransfer session,
      File part, int length, int total) async {
    if (length == 0) return;
    final file = await part.open();
    try {
      for (var start = 0; start < length && _current(job); start += blockBytes) {
        await _wifiCheck();
        if (!_current(job)) return;
        final count = min(blockBytes, length - start);
        final local = await file.read(count);
        if (!_current(job)) return;
        final verified = await session.read(start, start + count - 1, total);
        if (!_current(job)) return;
        if (verified.length != count || !listEquals(local, verified)) {
          throw const OfflineException('Partial file failed integrity verification. Delete this download and start again.');
        }
      }
    } finally {
      await file.close();
    }
  }
  Future<void> _pump()async{
    if(_running||_disposed||_suspended||!_jobs.any((j)=>j.status==OfflineStatus.queued))return;
    _running=true;
    bool leased=false;
    try{
      if(beginQueue!=null){
        try{await beginQueue!();leased=true;}
        catch(_){
          for(final job in _jobs.where((j)=>j.status==OfflineStatus.queued)){
            job.status=OfflineStatus.paused;
            job.error='Background download service unavailable. Open isme.gg and resume.';
          }
          if(!_disposed){try{_persist();}catch(_){_notify();}}
          return;
        }
      }
      while(!_disposed&&!_suspended){
        final job=_jobs.where((j)=>j.status==OfflineStatus.queued).firstOrNull;
        if(job==null)break;
        await _run(job);
      }
    }finally{
      if(leased&&endQueue!=null){try{await endQueue!();}catch(_){}}
      _running=false;
      if(!_disposed&&!_suspended&&_jobs.any((j)=>j.status==OfflineStatus.queued))unawaited(_pump());
    }
  }
  Future<void> _run(OfflineJob job)async{
    _active=job;job.status=OfflineStatus.resolving;job.speed=0;_notify();
    RandomAccessFile? output;
    try{
      await _wifiCheck();
      if(!_current(job))return;
      final session=transfer();_session=session;
      if(job.source!=null&&session is! SelectableOfflineTransfer)throw const OfflineException('Manual source selection unavailable.');
      final ready=await (session is SelectableOfflineTransfer?
        session.openSelected(job.movie,job.episode,source:job.source,identity:job.identity):
        session.open(job.movie,job.episode));
      if(!_current(job))return;
      if(ready.bytes<=0||ready.bytes>maxFileBytes||!validExtension(ready.extension)||
         !RegExp(r'^[a-fA-F0-9]{40}:[0-9]+:[0-9]+$').hasMatch(ready.identity)){
        throw const OfflineException('Media file could not be verified.');
      }
      if(job.source!=null&&job.source!.key!=ready.source?.key){
        throw const OfflineException('Selected download source changed. No data was appended.');
      }
      final part=_partial(job), existing=part.existsSync()?part.lengthSync():0;
      if(existing>0&&(ready.identity!=job.identity||ready.bytes!=job.total||
          ready.extension!=job.extension||existing>ready.bytes)){
        throw const OfflineException('The available file changed. Delete this download and start again.');
      }
      // The library has no fixed aggregate cap; reserve actual free space
      // for both temporary torrent pieces and the remaining output bytes.
      if(ready.availableBytes<ready.bytes+(ready.bytes-existing)){
        throw const OfflineException('Not enough free storage for offline media and temporary pieces.');
      }
      await _verifyPartial(job, session, part, existing, ready.bytes);
      if (!_current(job)) return;
      job.source=ready.source??job.source;
      job.fileName=ready.fileName;
      job.identity=ready.identity;job.extension=ready.extension;
      job.total=ready.bytes;job.received=existing;job.status=OfflineStatus.downloading;
      _persist();
      output=await part.open(mode:FileMode.append);
      final watch=Stopwatch()..start();
      var sampleBytes=job.received;
      while(job.received<job.total&&_current(job)){
        await _wifiCheck();
        if(!_current(job))return;
        if(await session.available()<job.total-job.received){
          throw const OfflineException('Not enough free storage. Free space and retry.');
        }
        if(!_current(job))return;
        final end=min(job.received+blockBytes,job.total)-1;
        final bytes=await session.read(job.received,end,job.total);
        if(!_current(job))return;
        if(bytes.length!=end-job.received+1)throw const OfflineException('Incomplete verified media range.');
        await _wifiCheck();
        if (!_current(job)) return;
        await output.writeFrom(bytes);await output.flush();
        job.received=end+1;
        if(watch.elapsedMilliseconds>=500){
          job.speed=(job.received-sampleBytes)*1000/watch.elapsedMilliseconds;
          sampleBytes=job.received;watch.reset();
        }
        _notify();
      }
      if(!_current(job))return;
      await output.close();output=null;
      if(await part.length()!=job.total)throw const OfflineException('Incomplete media file.');
      if(!_current(job))return;
      job.digest=(await sha256.bind(part.openRead()).first).toString();
      if(!_current(job))return;
      _persist();
      part.renameSync(_complete(job).path);
      job.status=OfflineStatus.complete;job.speed=0;job.error='';_persist();
    }catch(error){
      if(_current(job)){
        job.status=OfflineStatus.failed;job.speed=0;
        debugPrint('Offline transfer interrupted: ${error.runtimeType}');
        job.error=error is OfflineException?error.message:error is FileSystemException?
          'Could not write local media. Check available storage and resume.':
          'Transfer interrupted. Verified progress saved; resume to retry.';
        _notify();
      }
    }finally{
      try{await output?.close();}catch(_){}
      _abort();try{await _closing;}catch(_){}
      _session=null;_closing=null;
      if(job.status==OfflineStatus.complete&&!_deletePending.contains(job.id)){
        try{await publish(job);}catch(_){/* Completed private file remains playable. */}
      }
      _active=null;job.speed=0;
      if(_deletePending.remove(job.id)){try{_remove(job);}catch(_){job.error='Could not delete the local file.';}}
      if(!_disposed){try{_persist();}catch(_){job.error='Could not save download state.';_notify();}}
    }
  }
  @override void dispose(){
    _disposed=true;_suspended=true;
    _abort();onDispose?.call();super.dispose();
  }
}

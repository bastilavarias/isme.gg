import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'engine.dart';

enum OfflineStatus { queued, resolving, downloading, paused, failed, complete }

class OfflineReady {
  final String identity, extension;
  final int bytes, availableBytes;
  const OfflineReady(this.identity, this.extension, this.bytes, this.availableBytes);
}

/// Transfer adapter owns an independent, authenticated local media session.
/// The bytes returned by read must already have been verified by the engine.
abstract interface class OfflineTransfer {
  Future<OfflineReady> open(Movie movie, String episode);
  Future<Uint8List> read(int start, int end, int total);
  Future<int> available();
  Future<void> close();
}

class OfflineException implements Exception {
  final String message;
  const OfflineException(this.message);
  @override String toString() => message;
}

class OfflineJob {
  final String id, episode;
  final Movie movie;
  OfflineStatus status;
  String identity='', extension='', digest='', error='';
  int total=0, received=0;
  String verifiedStamp='';
  double speed=0;
  OfflineJob(this.id, this.movie, this.episode, {this.status=OfflineStatus.queued});
  double? get progress => total>0 ? (received/total).clamp(0.0,1.0).toDouble() : null;
  Map<String,dynamic> toJson()=>{'id':id,'movie':movie.toJson(),'episode':episode,
    'status':status.name,'identity':identity,'extension':extension,'digest':digest,'total':total,'verifiedStamp':verifiedStamp};
  static OfflineJob fromJson(Map<String,dynamic> row){
    final id=row['id'] as String;
    if(!RegExp(r'^[a-f0-9]{32}$').hasMatch(id))throw const FormatException('Invalid download record');
    final job=OfflineJob(id,Movie.fromJson(row['movie'] as Map<String,dynamic>),row['episode'] as String? ?? '',
      status:OfflineStatus.paused);
    job.identity=row['identity'] as String? ?? '';
    job.extension=row['extension'] as String? ?? '';
    job.digest=row['digest'] as String? ?? '';
    job.verifiedStamp=row['verifiedStamp'] as String? ?? '';
    job.total=row['total'] as int? ?? 0;
    if(job.total<0||job.total>OfflineDownloads.maxFileBytes||
        (job.extension.isNotEmpty&&!OfflineDownloads.validExtension(job.extension))) {
      throw const FormatException('Invalid download metadata');
    }
    return job;
  }
}

class OfflineDownloads extends ChangeNotifier {
  static const maxFileBytes=7*1024*1024*1024;
  static const blockBytes=512*1024;
  final Directory root;
  final OfflineTransfer Function() transfer;
  final Future<bool> Function()? wifi;
  final List<OfflineJob> _jobs=[];
  bool _wifiOnly=true, _disposed=false, _running=false, _suspended=false;
  OfflineJob? _active;
  OfflineTransfer? _session;
  Future<void>? _closing;
  final Set<String> _deletePending={};
  OfflineDownloads(this.root,{required this.transfer,this.wifi}){
    _rejectLink(root.path);
    root.createSync(recursive:true);
    _restore();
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
          _complete(job).existsSync()&&_complete(job).lengthSync()==job.total){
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
  void enqueue(Movie movie,{String episode=''}){
    if(_disposed||contains(movie,episode))return;
    if(_jobs.length>=100)throw const OfflineException('Download library is full.');
    final random=Random.secure();
    final id=List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    final job=OfflineJob(id,movie,episode,status:_suspended?OfflineStatus.paused:OfflineStatus.queued);
    _jobs.add(job);
    try{_persist();}catch(_){_jobs.remove(job);rethrow;}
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
  void remove(OfflineJob job){
    if(!_jobs.contains(job))return;
    if(busy(job)){_deletePending.add(job.id);pause(job);return;}
    _remove(job);_persist();
  }
  void _remove(OfflineJob job){
    for(final file in [_partial(job),if(job.extension.isNotEmpty)_complete(job)]){
      if(file.existsSync())file.deleteSync();
    }
    _jobs.remove(job);
  }
  // A successful full verification is reusable only for the same file metadata.
  // Small files are cheap to hash; always check them. Large app-private files
  // avoid multi-GiB reads on every playback. This is not an adversarial tamper proof.
  static const verificationCacheMinBytes=8*1024*1024;
  static String _stamp(FileStat stat)=>'${stat.size}:${stat.modified.microsecondsSinceEpoch}:${stat.changed.microsecondsSinceEpoch}';
  Future<String?> playablePath(OfflineJob job,{bool forceVerify=false})async{
    if(_disposed||!_jobs.contains(job)||job.status!=OfflineStatus.complete||!validExtension(job.extension))return null;
    try{
      final file=_complete(job);
      final before=await file.stat();
      if(before.type!=FileSystemEntityType.file||before.size!=job.total||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(job.digest))return null;
      final stamp=_stamp(before);
      if(!forceVerify&&job.total>=verificationCacheMinBytes&&job.verifiedStamp==stamp){
        _rejectLink(file.path);
        return !_disposed&&_jobs.contains(job)?file.path:null;
      }
      final hash=(await sha256.bind(file.openRead()).first).toString();
      final after=await file.stat();
      _rejectLink(file.path);
      if(hash!=job.digest||_stamp(after)!=stamp||after.type!=FileSystemEntityType.file||
          _disposed||!_jobs.contains(job)){
        job.verifiedStamp='';
        if(!_disposed&&_jobs.contains(job)){try{_save();}catch(_){}}
        return null;
      }
      job.verifiedStamp=stamp;
      try{_save();}catch(_){} // Failed cache persistence must not block verified playback.
      return file.path;
    }catch(_){return null;}
  }
  void _abort(){
    final session=_session;
    if(session!=null)_closing??=session.close().catchError((Object _){});
  }
  bool _current(OfflineJob job)=>!_disposed&&!_suspended&&identical(_active,job)&&
      (job.status==OfflineStatus.resolving||job.status==OfflineStatus.downloading);
  Future<void> _wifiCheck()async{
    if(_wifiOnly&&wifi!=null&&!await wifi!())throw const OfflineException('Waiting for Wi-Fi. Resume on Wi-Fi or change the setting.');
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
    if(_running||_disposed||_suspended)return;
    _running=true;
    try{
      while(!_disposed&&!_suspended){
        final job=_jobs.where((j)=>j.status==OfflineStatus.queued).firstOrNull;
        if(job==null)break;
        await _run(job);
      }
    }finally{_running=false;}
  }
  Future<void> _run(OfflineJob job)async{
    _active=job;job.status=OfflineStatus.resolving;job.speed=0;_notify();
    RandomAccessFile? output;
    try{
      await _wifiCheck();
      if(!_current(job))return;
      final session=transfer();_session=session;
      final ready=await session.open(job.movie,job.episode);
      if(!_current(job))return;
      if(ready.bytes<=0||ready.bytes>maxFileBytes||!validExtension(ready.extension)||
         !RegExp(r'^[a-fA-F0-9]{40}:[0-9]+:[0-9]+$').hasMatch(ready.identity)){
        throw const OfflineException('Media file could not be verified.');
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
      final beforeHash=await part.stat();
      job.digest=(await sha256.bind(part.openRead()).first).toString();
      if(_stamp(await part.stat())!=_stamp(beforeHash))throw const OfflineException('Media changed during verification.');
      if(!_current(job))return;
      _persist();
      final completed=part.renameSync(_complete(job).path);
      final finalized=completed.statSync();
      if(finalized.type==FileSystemEntityType.file&&finalized.size==job.total&&
          finalized.modified==beforeHash.modified){job.verifiedStamp=_stamp(finalized);}
      job.status=OfflineStatus.complete;job.speed=0;job.error='';_persist();
    }catch(error){
      if(_current(job)){
        job.status=OfflineStatus.failed;job.speed=0;
        job.error=error is OfflineException?error.message:'Transfer interrupted. Check storage and connectivity, then retry.';
        _notify();
      }
    }finally{
      try{await output?.close();}catch(_){}
      _abort();try{await _closing;}catch(_){}
      _session=null;_closing=null;_active=null;job.speed=0;
      if(_deletePending.remove(job.id)){try{_remove(job);}catch(_){job.error='Could not delete the local file.';}}
      if(!_disposed){try{_persist();}catch(_){job.error='Could not save download state.';_notify();}}
    }
  }
  @override void dispose(){
    _disposed=true;_suspended=true;
    _abort();super.dispose();
  }
}

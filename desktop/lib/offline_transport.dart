import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/media_identity.dart';
import 'package:ismegg/offline_downloads.dart';
import 'package:ismegg/offline_transport.dart' show OfflineRangeReader, offlineReady;
import 'package:path_provider/path_provider.dart';
import 'native_engine.dart';

class DesktopOfflinePublication implements OfflinePublication {
  final Directory root;
  DesktopOfflinePublication(this.root);
  File target(OfflineJob job){
    final folder=Directory(root.path+Platform.pathSeparator+job.id);
    for(final path in [root.path,folder.path]){
      if(FileSystemEntity.typeSync(path,followLinks:false)==FileSystemEntityType.link)throw const OfflineException('Unsafe download folder.');
    }
    final file=File(folder.path+Platform.pathSeparator+offlineFileName(job));
    if(FileSystemEntity.typeSync(file.path,followLinks:false)==FileSystemEntityType.link)throw const OfflineException('Unsafe download file.');
    return file;
  }
  @override Future<String> publish(OfflineJob job,File file)async{
    final dest=target(job);
    await dest.parent.create(recursive:true);
    if(await dest.exists()){
      if(await dest.length()==job.total&&(await sha256.bind(dest.openRead()).first).toString()==job.digest)return dest.path;
      throw const OfflineException('A different file already exists in the download folder.');
    }
    final temp=File(dest.path+'.partial');
    if(FileSystemEntity.typeSync(temp.path,followLinks:false)==FileSystemEntityType.link)throw const OfflineException('Unsafe temporary file.');
    try{
      await file.copy(temp.path);
      if(await temp.length()!=job.total||(await sha256.bind(temp.openRead()).first).toString()!=job.digest)throw const OfflineException('File integrity verification failed.');
      if(await dest.exists())throw const OfflineException('Download file already exists.');
      await temp.rename(dest.path);
      return dest.path;
    }catch(_){try{await temp.delete();}catch(_){}rethrow;}
  }
  @override Future<bool> readable(OfflineJob job)async{
    final dest=target(job);
    return job.published==dest.path&&await dest.exists()&&await dest.length()==job.total;
  }
  @override Future<void> delete(OfflineJob job)async{
    final dest=target(job);
    if(job.published!=dest.path)throw const OfflineException('Unknown download file.');
    if(await dest.exists())await dest.delete();
    try{await dest.parent.delete();}catch(_){}
  }
}
class DesktopOfflineTransfer implements SelectableOfflineTransfer {
  final DesktopNativeEngine _engine=DesktopNativeEngine();
  final _client=http.Client();
  OfflineRangeReader? _reader;
  bool _closed=false;
  static String? _volume(String path)=>RegExp(r'^([a-zA-Z]:)[\\/]').firstMatch(path)?.group(1)?.toLowerCase();
  static bool sameStorageVolume(String libraryPath, String cachePath) {
    final volume = _volume(libraryPath);
    return volume != null && volume == _volume(cachePath);
  }
  static Future<OfflineDownloads?> create()async{
    if(!Platform.isWindows)return null;
    final support=await getApplicationSupportDirectory();
    final root=Directory(support.path+Platform.pathSeparator+'offline-v1');
    // The engine reports actual cache-volume free space. Do not use that
    // figure to reserve bytes on a different volume.
    if(!sameStorageVolume(root.absolute.path,Directory.systemTemp.absolute.path)){
      throw const OfflineException('Offline storage and temporary media must use the same drive.');
    }
    Directory? downloads;
    try{downloads=await getDownloadsDirectory();}catch(_){/* Retain private offline storage. */}
    final manager=OfflineDownloads(root,transfer:DesktopOfflineTransfer.new,lookupSources:lookupSources,
      publication:downloads==null?null:DesktopOfflinePublication(Directory(downloads.path+Platform.pathSeparator+'isme.gg')));
    unawaited(manager.migrateCompleted());
    return manager;
  }
  static Future<List<OfflineSource>> lookupSources(Movie movie,String episode)async{
    final engine=DesktopNativeEngine();
    try{
      await engine.connect();
      final result=await engine.request('/api/offline-sources',body:{
        'id':movie.id,'title':movie.title,'episode':episode,'year':movie.year,
        'releaseDate':episode.isEmpty?movie.releaseDate:''
      },timeout:const Duration(seconds:35));
      return OfflineSource.list(result['sources']);
    }finally{await engine.close();}
  }
  @override Future<OfflineReady> open(Movie movie,String episode)=>openSelected(movie,episode);
  @override Future<OfflineReady> openSelected(Movie movie,String episode,{OfflineSource? source,String identity=''})async{
    if(_closed)throw const OfflineException('Transfer stopped.');
    if(movie.comingSoonAt(DateTime.now()))throw const OfflineException('Media has not been released.');
    await _engine.connect();
    if(_closed)throw const OfflineException('Transfer stopped.');
    final start=await _engine.request('/api/start',body:{'id':movie.id,'title':movie.title,'year':movie.year,'releaseDate':episode.isEmpty?movie.releaseDate:'','source':0,'episode':episode,
      if(source!=null)'offlineKey':source.key,if(identity.isNotEmpty)'offlineIdentity':identity});
    final generation=start['generation'];
    if(generation is! int)throw const OfflineException('Missing playback generation.');
    final watch=Stopwatch()..start();
    while(!_closed&&watch.elapsed<const Duration(minutes:2)){
      final state=await _engine.request('/api/state');
      if(!MediaIdentity.sessionFor(state,movie.id,generation))throw const OfflineException('Playback session mismatch.');
      if(state['status']=='error')throw OfflineException(source!=null||identity.isNotEmpty?'Could not prepare the saved source. Retry when available.':'Could not prepare this media.');
      if(state['status']=='ready'){
        if(!MediaIdentity.readyFor(state,movie.id,expectedEpisode:episode)){
          throw const OfflineException('Playback identity mismatch.');
        }
        final ready=offlineReady(state);
        final path=state['streamUrl'] as String;
        final uri=_engine.streamUri(path);
        _reader=OfflineRangeReader(_client,Uri.parse(uri.origin),_engine.headers,path);
        return ready;
      }
      await Future<void>.delayed(const Duration(milliseconds:400));
    }
    throw const OfflineException('Media preparation timed out.');
  }
  @override Future<Uint8List> read(int start,int end,int total)=>_reader!.read(start,end,total);
  @override Future<int> available()async{
    final state=await _engine.request('/api/state');
    final storage=state['storage'];
    final bytes=storage is Map?storage['availableBytes']:null;
    return bytes is int?bytes:0;
  }
  @override Future<void> close()async{
    if(_closed)return;
    _closed=true;_client.close();await _engine.close();
  }
}

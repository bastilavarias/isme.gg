import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:ismegg/engine.dart';
import 'package:ismegg/media_identity.dart';
import 'package:ismegg/offline_downloads.dart';
import 'package:ismegg/offline_transport.dart' show OfflineRangeReader, offlineReady;
import 'package:path_provider/path_provider.dart';
import 'native_engine.dart';

class DesktopOfflineTransfer implements OfflineTransfer {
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
    return OfflineDownloads(root,transfer:DesktopOfflineTransfer.new);
  }
  @override Future<OfflineReady> open(Movie movie,String episode)async{
    if(_closed)throw const OfflineException('Transfer stopped.');
    await _engine.connect();
    if(_closed)throw const OfflineException('Transfer stopped.');
    await _engine.request('/api/start',body:{'id':movie.id,'title':movie.title,'year':movie.year,'source':0,'episode':episode});
    final watch=Stopwatch()..start();
    while(!_closed&&watch.elapsed<const Duration(minutes:2)){
      final state=await _engine.request('/api/state');
      if(state['status']=='error')throw const OfflineException('Could not prepare this media.');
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

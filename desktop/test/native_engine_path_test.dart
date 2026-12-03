import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/native_engine.dart';
import 'package:ismegg_desktop/offline_transport.dart';

void main(){
  late Directory root;
  setUp(()=>root=Directory.systemTemp.createTempSync('isme-engine-path-'));
  tearDown(()=>root.deleteSync(recursive:true));
  Directory folder(String relative)=>Directory('${root.path}/$relative')..createSync(recursive:true);
  void prepare(Directory dir){
    File('${dir.path}/classes/gg/isme/desktop/DesktopServer.class')..createSync(recursive:true);
    Directory('${dir.path}/dependency').createSync(recursive:true);
    DesktopNativeEngine.nativeLibrary(dir).createSync(recursive:true);
  }
  test('finds development engine from a nested executable despite a stale override',(){
    final executable=folder('project/desktop/build/windows/x64/runner/Debug');
    final engine=folder('project/desktop/native-engine/target');
    prepare(engine);
    final found=DesktopNativeEngine.resolveEngineDirectory(
      configuredPath:folder('stale').path,executableDirectory:executable,workingDirectory:folder('elsewhere'));
    expect(FileSystemEntity.identicalSync(found.path,engine.path),isTrue);
  });
  test('prefers a valid explicit override and otherwise uses the bundled engine',(){
    final executable=folder('portable');
    final bundled=folder('portable/engine');
    final override=folder('override');
    prepare(bundled);
    prepare(override);
    expect(FileSystemEntity.identicalSync(DesktopNativeEngine.resolveEngineDirectory(configuredPath:override.path,
      executableDirectory:executable,workingDirectory:root).path,override.path),isTrue);
    expect(FileSystemEntity.identicalSync(DesktopNativeEngine.resolveEngineDirectory(configuredPath:folder('invalid').path,
      executableDirectory:executable,workingDirectory:root).path,bundled.path),isTrue);
  });
  test('offline storage budget accepts only a shared Windows drive', () {
    expect(DesktopOfflineTransfer.sameStorageVolume(r'C:\Library', r'c:\Cache'), isTrue);
    expect(DesktopOfflineTransfer.sameStorageVolume(r'D:\Library', r'C:\Cache'), isFalse);
    expect(DesktopOfflineTransfer.sameStorageVolume(r'\\server\share', r'C:\Cache'), isFalse);
  });
}

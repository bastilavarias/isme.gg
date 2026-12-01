import 'package:flutter_test/flutter_test.dart';
import 'package:ismegg_desktop/ace_runtime.dart';

void main(){
  test('finds registry and documented AppData paths',(){
    expect(AceRuntime.engineCandidates(r'D:\Programs\ACEStream',r'C:\Users\Example\AppData\Roaming'),[
      r'D:\Programs\ACEStream\engine\ace_engine.exe',
      r'D:\Programs\ACEStream\ace_engine.exe',
      r'C:\Users\Example\AppData\Roaming\ACEStream\engine\ace_engine.exe',
      r'C:\Users\Example\AppData\Roaming\ACEStream\ace_engine.exe',
    ]);
  });
  test('console executable candidates use the same documented directories',(){
    expect(AceRuntime.engineCandidates(r'D:\Programs\ACEStream',null,console:true),[
      r'D:\Programs\ACEStream\engine\ace_console.exe',
      r'D:\Programs\ACEStream\ace_console.exe',
    ]);
  });
  test('rejects relative, UNC and traversing paths',(){
    expect(AceRuntime.engineCandidates(r'\\remote\share',null),isEmpty);
    expect(AceRuntime.engineCandidates(r'..\engine',null),isEmpty);
    expect(AceRuntime.engineCandidates(r'C:\foo\..\bar',null),isEmpty);
  });
  test('portable root is private to the local user and launch arguments isolate state',(){
    final root=AceRuntime.portableRoot(r'C:\Users\Example\AppData\Local');
    expect(root,r'C:\Users\Example\AppData\Local\ismegg\dependencies\ace\portable-3.2.8');
    expect(AceRuntime.portableRoot(r'\\remote\share'),isNull);
    expect(AceRuntime.portableRoot(r'C:\foo\..\bar'),isNull);
    expect(AceRuntime.portableArgs(root!),[
      '--client-console','--http-port','6878',
      '--state-dir',r'C:\Users\Example\AppData\Local\ismegg\dependencies\ace\portable-3.2.8\state',
      '--cache-dir',r'C:\Users\Example\AppData\Local\ismegg\dependencies\ace\portable-3.2.8\cache',
      '--cache-max-bytes','1073741824',
    ]);
  });
  test('requires a recognizable engine version response',(){
    expect(AceRuntime.validVersion({'result':{'code':3017000,'version':'3.1.70','platform':'win32'},'error':null}),isTrue);
    expect(AceRuntime.validVersion({'result':{'version':'test'}}),isFalse);
    expect(AceRuntime.validVersion({'error':'unavailable'}),isFalse);
    expect(AceRuntime.validVersion('not an engine'),isFalse);
  });
}

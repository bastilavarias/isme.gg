import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/offline_downloads.dart';
import 'package:ismegg/offline_transport.dart';

const fixture=Movie(id:'imdb:tt1234567',title:'Authorized fixture',year:'2026');
class FakeTransfer implements OfflineTransfer {
  final int total, space;
  final String hash;
  final bool hold;
  final gate=Completer<Uint8List>();
  FakeTransfer({this.total=1024,this.space=100000000,this.hash='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',this.hold=false});
  @override Future<OfflineReady> open(Movie movie,String episode)async=>OfflineReady('$hash:0:$total','mp4',total,space);
  @override Future<int> available()async=>space;
  @override Future<Uint8List> read(int start,int end,int total)async{
    if(hold&&start>0)return gate.future;
    return Uint8List.fromList(List.filled(end-start+1,7));
  }
  @override Future<void> close()async{
    if(hold&&!gate.isCompleted)gate.complete(Uint8List(0));
  }
}
Future<void> until(bool Function() condition)async{
  for(var i=0;i<500;i++){
    if(condition())return;
    await Future<void>.delayed(const Duration(milliseconds:10));
  }
  fail('Transfer did not settle');
}
void main(){
  late Directory root;
  setUp(()=>root=Directory.systemTemp.createTempSync('isme-offline-test'));
  tearDown(()=>root.deleteSync(recursive:true));
  test('complete file persists, is playable offline and rejects corruption',()async{
    final manager=OfflineDownloads(root,transfer:()=>FakeTransfer());
    manager.enqueue(fixture);
    await until(()=>manager.jobs.single.status==OfflineStatus.complete&&manager.active==null);
    final path=await manager.playablePath(manager.jobs.single);
    expect(path,isNotNull);
    manager.dispose();
    final restored=OfflineDownloads(root,transfer:()=>FakeTransfer());
    expect(restored.jobs.single.status,OfflineStatus.complete);
    expect(await restored.playablePath(restored.jobs.single),path);
    File(path!).writeAsBytesSync(List.filled(1024,9));
    expect(await restored.playablePath(restored.jobs.single),isNull);
    restored.remove(restored.jobs.single);
    expect(restored.jobs,isEmpty);
    expect(File(path).existsSync(),isFalse);
    restored.dispose();
  });
  test('partial transfer cannot resume against a different file identity',()async{
    var changed=false;
    final manager=OfflineDownloads(root,transfer:()=>FakeTransfer(total:OfflineDownloads.blockBytes+1024,
      hold:!changed,hash:changed?'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb':'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'));
    manager.enqueue(fixture);
    await until(()=>manager.jobs.single.received==OfflineDownloads.blockBytes);
    final job=manager.jobs.single;
    manager.pause(job);
    await until(()=>manager.active==null);
    expect(job.status,OfflineStatus.paused);
    expect(await manager.playablePath(job),isNull);
    changed=true;manager.resume(job);
    await until(()=>job.status==OfflineStatus.failed&&manager.active==null);
    expect(job.error,contains('changed'));
    expect(job.received,OfflineDownloads.blockBytes);
    manager.remove(job);manager.dispose();
  });
  test('storage budget refuses oversized transfer',()async{
    final manager=OfflineDownloads(root,transfer:()=>FakeTransfer(space:100));
    manager.enqueue(fixture);
    await until(()=>manager.jobs.single.status==OfflineStatus.failed&&manager.active==null);
    expect(manager.jobs.single.error,contains('storage'));
    expect(manager.usedBytes,0);
    manager.dispose();
  });
  test('Wi-Fi preference prevents opening transfer when disconnected',()async{
    var opened=false;
    final manager=OfflineDownloads(root,wifi:()async=>false,transfer:(){opened=true;return FakeTransfer();});
    manager.enqueue(fixture);
    await until(()=>manager.jobs.single.status==OfflineStatus.failed&&manager.active==null);
    expect(opened,isFalse);
    expect(manager.jobs.single.error,contains('Wi-Fi'));
    manager.dispose();
  });
  test('TV never creates an offline manager',()async{
    final engine=NativeEngine()..tv=true;
    expect(await AndroidOfflineTransfer.create(engine),isNull);
  });
  test('range reader rejects incorrect length or identity and accepts exact local ranges',()async{
    final origin=Uri.parse('http://127.0.0.1:9000');
    final good=MockClient((request)async=>http.Response.bytes([1,2,3],206,headers:{'content-range':'bytes 0-2/3','content-length':'3'}));
    expect(await OfflineRangeReader(good,origin,{},'/stream/video?session=1').read(0,2,3),[1,2,3]);
    final bad=MockClient((request)async=>http.Response.bytes([1,2,3],206,headers:{'content-range':'bytes 1-3/4','content-length':'3'}));
    await expectLater(OfflineRangeReader(bad,origin,{},'/stream/video?session=1').read(0,2,3),throwsA(isA<OfflineException>()));
    expect(()=>OfflineRangeReader(good,origin,{},'https://example.com/stream/video?session=1'),throwsA(isA<OfflineException>()));
    good.close();bad.close();
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/offline_downloads.dart';
import 'package:ismegg/offline_transport.dart';
import 'package:ismegg/offline_ui.dart';

const fixture=Movie(id:'imdb:tt1234567',title:'Authorized fixture',year:'2026');
class FakeTransfer implements OfflineTransfer {
  final int total, space;
  final String hash;
  final bool hold;
  final void Function()? onRead;
  final gate=Completer<Uint8List>();
  FakeTransfer({this.total=1024,this.space=100000000,this.hash='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',this.hold=false,this.onRead});
  @override Future<OfflineReady> open(Movie movie,String episode)async=>OfflineReady('$hash:0:$total','mp4',total,space);
  @override Future<int> available()async=>space;
  @override Future<Uint8List> read(int start,int end,int total)async{
    if(hold&&start>0)return gate.future;
    onRead?.call();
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
  test('large verified downloads reuse persisted stamps and reject changed bytes',()async{
    final total=OfflineDownloads.verificationCacheMinBytes;
    final manager=OfflineDownloads(root,transfer:()=>FakeTransfer(total:total));
    manager.enqueue(fixture);
    await until(()=>manager.active==null&&manager.jobs.single.status==OfflineStatus.complete);
    final job=manager.jobs.single;
    expect(job.verifiedStamp,isNotEmpty);
    final path=await manager.playablePath(job);
    expect(path,isNotNull);
    final stamp=job.verifiedStamp;
    manager.dispose();
    final restored=OfflineDownloads(root,transfer:()=>FakeTransfer());
    final saved=restored.jobs.single;
    expect(saved.verifiedStamp,stamp);
    expect(await restored.playablePath(saved),path);
    expect(await restored.playablePath(saved,forceVerify:true),path);
    final file=File(path!);
    final oldModified=file.lastModifiedSync();
    final altered=file.readAsBytesSync()..[0]=9;
    file.writeAsBytesSync(altered);
    // Use an explicit timestamp change to avoid filesystem granularity races.
    file.setLastModifiedSync(oldModified.add(const Duration(seconds:2)));
    expect(file.lengthSync(),total);
    expect(await restored.playablePath(saved),isNull);
    expect(saved.verifiedStamp,isEmpty);
    restored.dispose();
  });
  test('legacy completed files without verification stamp are rechecked',()async{
    final manager=OfflineDownloads(root,transfer:()=>FakeTransfer(total:OfflineDownloads.verificationCacheMinBytes));
    manager.enqueue(fixture);
    await until(()=>manager.active==null&&manager.jobs.single.status==OfflineStatus.complete);
    manager.dispose();
    final manifest=File('${root.path}/downloads.json');
    final data=jsonDecode(manifest.readAsStringSync()) as Map<String,dynamic>;
    (data['jobs'] as List).single.remove('verifiedStamp');
    manifest.writeAsStringSync(jsonEncode(data));
    final restored=OfflineDownloads(root,transfer:()=>FakeTransfer());
    final job=restored.jobs.single;
    expect(job.verifiedStamp,isEmpty);
    final path=await restored.playablePath(job);
    expect(path,isNotNull);
    expect(job.verifiedStamp,isNotEmpty);
    File(path!).deleteSync();
    expect(await restored.playablePath(job),isNull);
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
  test('corrupted partial bytes cannot be finalized as an offline file', () async {
    var hold = true;
    final manager = OfflineDownloads(root, transfer: () => FakeTransfer(
      total: OfflineDownloads.blockBytes + 1024, hold: hold));
    manager.enqueue(fixture);
    await until(() => manager.jobs.single.received == OfflineDownloads.blockBytes);
    final job = manager.jobs.single;
    manager.pause(job);
    await until(() => manager.active == null);
    final partial = root.listSync().whereType<File>().singleWhere((f) => f.path.endsWith('.part'));
    final corrupted = partial.readAsBytesSync()..[0] = 9;
    partial.writeAsBytesSync(corrupted);
    hold = false;
    manager.resume(job);
    await until(() => manager.active == null && job.status != OfflineStatus.queued);
    expect(job.status, OfflineStatus.failed);
    expect(job.error, contains('integrity'));
    expect(await manager.playablePath(job), isNull);
    manager.dispose();
  });
  test('an intact interrupted download can resume after the manager restarts', () async {
    const total = OfflineDownloads.blockBytes + 1024;
    final first = OfflineDownloads(root, transfer: () => FakeTransfer(total: total, hold: true));
    first.enqueue(fixture);
    await until(() => first.jobs.single.received == OfflineDownloads.blockBytes);
    first.suspend();
    await until(() => first.active == null);
    first.dispose();
    final restored = OfflineDownloads(root, transfer: () => FakeTransfer(total: total));
    final job = restored.jobs.single;
    expect(job.status, OfflineStatus.paused);
    expect(job.received, OfflineDownloads.blockBytes);
    restored.resume(job);
    await until(() => restored.active == null && job.status == OfflineStatus.complete);
    expect(File((await restored.playablePath(job))!).lengthSync(), total);
    restored.dispose();
  });
  test('a failed manifest write preserves the prior Wi-Fi preference and job state', () async {
    final manager = OfflineDownloads(root, wifi: () async => false, transfer: () => FakeTransfer());
    manager.enqueue(fixture);
    await until(() => manager.active == null && manager.jobs.single.status == OfflineStatus.failed);
    final job = manager.jobs.single;
    final error = job.error;
    Directory('${root.path}/downloads.json.next').createSync();
    expect(() => manager.setWifiOnly(false), throwsA(isA<FileSystemException>()));
    expect(manager.wifiOnly, isTrue);
    expect(() => manager.resume(job), throwsA(isA<FileSystemException>()));
    expect(job.status, OfflineStatus.failed);
    expect(job.error, error);
    manager.dispose();
  });
  test('storage budget refuses oversized transfer',()async{
    final manager=OfflineDownloads(root,transfer:()=>FakeTransfer(space:100));
    manager.enqueue(fixture);
    await until(()=>manager.jobs.single.status==OfflineStatus.failed&&manager.active==null);
    expect(manager.jobs.single.error,contains('storage'));
    expect(manager.usedBytes,0);
    manager.dispose();
  });
  test('per-file limit rejects oversized metadata without opening a range', () async {
    final manager = OfflineDownloads(root,
      transfer: () => FakeTransfer(total: OfflineDownloads.maxFileBytes + 1));
    manager.enqueue(fixture);
    await until(() => manager.active == null && manager.jobs.single.status == OfflineStatus.failed);
    expect(manager.usedBytes, 0);
    expect(root.listSync().where((file) => file.path.endsWith('.part')), isEmpty);
    manager.dispose();
  });
  test('library can exceed 20 GiB if actual free space permits', () async {
    const priorBytes = 21 * 1024 * 1024 * 1024;
    final manager = OfflineDownloads(root, transfer: () => FakeTransfer());
    manager.suspend();
    for (var i = 0; i < 3; i++) {
      manager.enqueue(Movie(id: 'imdb:tt${2000000 + i}', title: 'Existing fixture'));
      manager.jobs.last.received = OfflineDownloads.maxFileBytes;
    }
    expect(manager.usedBytes, priorBytes);
    manager.foreground();
    manager.enqueue(fixture);
    await until(() => manager.active == null && manager.jobs.last.status == OfflineStatus.complete);
    expect(manager.usedBytes, priorBytes + 1024);
    expect(await manager.playablePath(manager.jobs.last), isNotNull);
    manager.dispose();
  });
  testWidgets('download confirmation has a short Download action and cancel does not enqueue', (tester) async {
    final manager = OfflineDownloads(root, transfer: () => FakeTransfer());
    manager.suspend();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => confirmOfflineDownload(context, manager, fixture),
        child: const Text('Open confirmation'))))));
    await tester.tap(find.text('Open confirmation'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Download'), findsOneWidget);
    expect(find.text('I have permission · Download'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(manager.jobs, isEmpty);
    await tester.tap(find.text('Open confirmation'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Download'));
    await tester.pumpAndSettle();
    expect(manager.jobs, hasLength(1));
    await tester.pumpWidget(MaterialApp(home: OfflinePage(manager: manager, play: (_, _, _) async {})));
    expect(find.text('Saved on this device · 0.0 MiB used'), findsOneWidget);
    expect(find.textContaining('limit'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    manager.dispose();
  });
  test('queue rejects duplicate targets and stops at 100 entries', () {
    final manager = OfflineDownloads(root, transfer: () => FakeTransfer());
    manager.suspend();
    manager.enqueue(fixture);
    manager.enqueue(fixture);
    expect(manager.jobs, hasLength(1));
    for (var i = 0; i < 99; i++) {
      manager.enqueue(Movie(id: 'imdb:tt${2000000 + i}', title: 'Queued fixture'));
    }
    expect(() => manager.enqueue(const Movie(id: 'imdb:tt9999999', title: 'Overflow')),
      throwsA(isA<OfflineException>()));
    expect(manager.jobs, hasLength(100));
    manager.dispose();
  });
  test('a linked partial path cannot write outside the download directory', () async {
    final outside = File('${root.path}/unrelated.mp4')..writeAsBytesSync([]);
    final library = Directory('${root.path}/offline');
    final manager = OfflineDownloads(library, transfer: () => FakeTransfer());
    manager.suspend();
    manager.enqueue(fixture);
    final job = manager.jobs.single;
    Link('${library.path}/${job.id}.part').createSync(outside.path);
    manager.foreground();
    manager.resume(job);
    await until(() => manager.active == null && job.status != OfflineStatus.queued);
    expect(job.status, OfflineStatus.failed);
    expect(outside.lengthSync(), 0);
    expect(await manager.playablePath(job), isNull);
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
  test('losing Wi-Fi during a range read prevents writing that block', () async {
    var wifi = true;
    final manager = OfflineDownloads(root, wifi: () async => wifi,
      transfer: () => FakeTransfer(onRead: () => wifi = false));
    manager.enqueue(fixture);
    await until(() => manager.active == null && manager.jobs.single.status == OfflineStatus.failed);
    expect(manager.jobs.single.error, contains('Wi-Fi'));
    expect(manager.jobs.single.received, 0);
    manager.dispose();
  });
  test('TV never creates an offline manager',()async{
    final engine=NativeEngine()..tv=true;
    expect(await AndroidOfflineTransfer.create(engine),isNull);
  });
  testWidgets('paused downloads without bytes do not show a running progress indicator', (tester) async {
    final manager = OfflineDownloads(root, transfer: () => FakeTransfer());
    manager.suspend();
    manager.enqueue(fixture);
    await tester.pumpWidget(MaterialApp(home: OfflinePage(manager: manager, play: (_, _, _) async {})));
    expect(find.text('Paused'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    manager.dispose();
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

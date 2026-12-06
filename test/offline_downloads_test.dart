import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
const manualSource=OfflineSource('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:0','Authorized.Fixture.Raw.Name');
class SelectableFixture extends FakeTransfer implements SelectableOfflineTransfer {
  final OfflineSource returned;
  final void Function(OfflineSource?,String)? onSelect;
  SelectableFixture({this.returned=manualSource,this.onSelect,super.hold,super.total,super.onRead});
  @override Future<OfflineReady> openSelected(Movie movie,String episode,{OfflineSource? source,String identity=''})async{
    onSelect?.call(source,identity);
    return OfflineReady('$hash:0:$total','mp4',total,space,source:returned);
  }
}
class FixturePublication implements OfflinePublication{
  final Directory root;
  bool fail=false;
  FixturePublication(this.root);
  File target(OfflineJob job)=>File('${root.path}/shared-${job.id}.${job.extension}');
  @override Future<String> publish(OfflineJob job,File file)async{
    if(fail)throw const OfflineException('Storage full');
    return (await file.copy(target(job).path)).path;
  }
  @override Future<bool> readable(OfflineJob job)async=>job.published==target(job).path&&await target(job).exists()&&await target(job).length()==job.total;
  @override Future<void> delete(OfflineJob job)async{if(await target(job).exists())await target(job).delete();}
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
    await restored.remove(restored.jobs.single);
    expect(restored.jobs,isEmpty);
    expect(File(path).existsSync(),isFalse);
    restored.dispose();
  });
  test('completed publication persists before private copy removal and survives restore',()async{
    final publication=FixturePublication(root);
    final manager=OfflineDownloads(root,transfer:FakeTransfer.new,publication:publication);
    manager.enqueue(fixture);
    await until(()=>manager.active==null&&manager.jobs.single.published.isNotEmpty);
    final job=manager.jobs.single,location=job.published;
    expect(File('${root.path}/${job.id}.${job.extension}').existsSync(),isFalse);
    expect(await manager.playablePath(job),location);
    manager.dispose();
    final restored=OfflineDownloads(root,transfer:FakeTransfer.new,publication:publication);
    expect(restored.jobs.single.status,OfflineStatus.complete);
    expect(await restored.playablePath(restored.jobs.single),location);
    await restored.remove(restored.jobs.single);
    expect(File(location).existsSync(),isFalse);
    restored.dispose();
  });
  test('failed publication retains verified local video and can migrate without transfer',()async{
    final publication=FixturePublication(root)..fail=true;
    final manager=OfflineDownloads(root,transfer:FakeTransfer.new,publication:publication);
    manager.enqueue(fixture);
    await until(()=>manager.active==null&&manager.jobs.single.status==OfflineStatus.complete);
    final job=manager.jobs.single,privatePath=await manager.playablePath(manager.jobs.single);
    expect(job.published,isEmpty);expect(privatePath,isNotNull);
    expect(job.error,'Storage full');
    publication.fail=false;
    await manager.migrateCompleted();
    expect(job.error,isEmpty);
    expect(job.published,isNotEmpty);
    expect(File(privatePath!).existsSync(),isFalse);
    expect(await manager.playablePath(job),job.published);
    manager.dispose();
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
    await manager.remove(job);manager.dispose();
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
    await tester.pumpWidget(MaterialApp(home: OfflinePage(manager: manager, play: (_, _) async {})));
    expect(find.text('Saved on this device · 0.0 MiB used'), findsOneWidget);
    expect(find.textContaining('limit'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    manager.dispose();
  });
  testWidgets('manual picker preserves raw label and persists selection',(tester)async{
    final manager=OfflineDownloads(root,transfer:SelectableFixture.new,lookupSources:(_,_)async=>[manualSource]);
    manager.suspend();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:()=>confirmOfflineDownload(context,manager,fixture),child:const Text('Open picker'))))));
    await tester.tap(find.text('Open picker'));await tester.pumpAndSettle();
    await tester.tap(find.text('Download source'));await tester.pumpAndSettle();
    expect(find.text(manualSource.name),findsOneWidget);
    await tester.tap(find.text(manualSource.name));await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton,'Download'));await tester.pumpAndSettle();
    expect(manager.jobs.single.source?.key,manualSource.key);
    await tester.pumpWidget(const SizedBox.shrink());manager.dispose();
    final restored=OfflineDownloads(root,transfer:SelectableFixture.new);
    expect(restored.jobs.single.source?.name,manualSource.name);
    restored.dispose();
  });
  test('manual source mismatch fails before reading any bytes',()async{
    var reads=0;
    final manager=OfflineDownloads(root,transfer:()=>SelectableFixture(
      returned:const OfflineSource('bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:0','Different fixture'),
      onRead:()=>reads++));
    manager.enqueue(fixture,source:manualSource);
    await until(()=>manager.active==null&&manager.jobs.single.status==OfflineStatus.failed);
    expect(reads,0);expect(manager.jobs.single.received,0);
    expect(manager.jobs.single.source?.key,manualSource.key);
    manager.dispose();
  });
  test('automatic pins resolved source for a resumed download',()async{
    final seen=<(String?,String)>[];
    var hold=true;
    final manager=OfflineDownloads(root,transfer:()=>SelectableFixture(
      total:OfflineDownloads.blockBytes+1024,hold:hold,onSelect:(source,identity)=>seen.add((source?.key,identity))));
    manager.enqueue(fixture);
    await until(()=>manager.active?.received==OfflineDownloads.blockBytes);
    manager.pauseAll();await until(()=>manager.active==null);
    hold=false;manager.resumeAll();
    await until(()=>manager.active==null&&manager.jobs.single.status==OfflineStatus.complete);
    expect(seen.first,(null,''));
    expect(seen.last,(manualSource.key,manager.jobs.single.identity));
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
  testWidgets('gallery export preserves native error and completed file',(tester)async{
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final channel=AndroidOfflineTransfer.channel;
    messenger.setMockMethodCallHandler(channel,(call)async{
      expect(call.method,'publishMedia');
      throw PlatformException(code:'OFFLINE_MEDIA',message:'Primary shared storage unavailable.');
    });
    final job=OfflineJob('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',fixture,'',status:OfflineStatus.complete)
      ..extension='mp4'..total=1024;
    final file=File('${root.path}/${job.id}.mp4')..writeAsBytesSync(List.filled(1024,7));
    try{
      await expectLater(AndroidOfflinePublication().publish(job,file),throwsA(
        isA<OfflineException>().having((e)=>e.message,'message',contains('Primary shared storage unavailable.'))));
      expect(file.lengthSync(),1024);
      expect(job.published,isEmpty);
    }finally{messenger.setMockMethodCallHandler(channel,null);}
  });
  testWidgets('TV cannot create an offline manager or open a transfer',(tester)async{
    final channel=AndroidOfflineTransfer.channel;
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls=<String>[];
    messenger.setMockMethodCallHandler(channel,(call)async{
      calls.add(call.method);
      return null;
    });
    try{
      final engine=NativeEngine()..tv=true;
      expect(await AndroidOfflineTransfer.create(engine),isNull);
      final transfer=AndroidOfflineTransfer(engine);
      try{
        await expectLater(transfer.open(fixture,''),throwsA(isA<OfflineException>()));
        expect(calls,isEmpty);
      }finally{await transfer.close();}
    }finally{messenger.setMockMethodCallHandler(channel,null);}
  });
  testWidgets('Android UI disposal does not pause worker and reopened UI sees progress',(tester)async{
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final channel=AndroidOfflineLibrary.channel;
    final calls=<String>[];
    var revision=0,received=1024;
    final job=OfflineJob('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',fixture,'',status:OfflineStatus.downloading)
      ..total=4096;
    messenger.setMockMethodCallHandler(channel,(call)async{
      calls.add(call.method);
      return jsonEncode({'count':1,'snapshot':{'revision':++revision,'active':job.id,'wifiOnly':true,
        'jobs':[{...job.toJson(),'received':received,'speed':512.0,'error':''}]}});
    });
    try{
      final first=await AndroidOfflineTransfer.create(NativeEngine());
      expect(first!.active!.received,1024);
      first.dispose();
      expect(calls,['snapshot']);
      received=3072;
      final reopened=await AndroidOfflineTransfer.create(NativeEngine());
      expect(reopened!.active!.received,3072);
      expect(reopened.active!.progress,.75);
      await reopened.pauseAll();
      expect(calls,['snapshot','snapshot','pauseAll']);
      reopened.dispose();
    }finally{messenger.setMockMethodCallHandler(channel,null);}
  });
  testWidgets('closing the download view cancels an outstanding request deadline',(tester)async{
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final channel=AndroidOfflineLibrary.channel;
    final response=Completer<String>();
    messenger.setMockMethodCallHandler(channel,(_)=>response.future);
    final library=AndroidOfflineLibrary();
    final request=library.refresh();
    final checked=expectLater(request,throwsA(isA<OfflineException>()));
    library.dispose();
    await checked;
    response.complete('{}');
    await tester.pump();
    messenger.setMockMethodCallHandler(channel,null);
  });
  test('batch deduplicates and shares one queue lease across episodes',()async{
    var starts=0,stops=0;
    final manager=OfflineDownloads(root,transfer:()=>FakeTransfer(),
      beginQueue:()async{starts++;},endQueue:()async{stops++;});
    expect(manager.enqueueBatch([(fixture,'1:1:1'),(fixture,'1:1:1'),(fixture,'1:1:2')]),2);
    expect(manager.enqueueBatch([(fixture,'1:1:1')]),0);
    await until(()=>stops==1);
    expect(starts,1);
    expect(manager.jobs.map((j)=>j.status),[OfflineStatus.complete,OfflineStatus.complete]);
    manager.dispose();
  });
  test('a failed background lease pauses all queued jobs without opening a transfer',()async{
    var opened=false;
    final manager=OfflineDownloads(root,transfer:(){opened=true;return FakeTransfer();},
      beginQueue:()async{throw StateError('service denied');});
    manager.enqueueBatch([(fixture,'1:1:1'),(fixture,'1:1:2')]);
    await until(()=>manager.jobs.every((j)=>j.status==OfflineStatus.paused));
    expect(opened,isFalse);
    expect(manager.jobs.first.error,contains('service unavailable'));
    manager.dispose();
  });
  test('pause all preserves queued episodes and resume all completes the batch',()async{
    var hold=true;
    final manager=OfflineDownloads(root,transfer:()=>FakeTransfer(total:OfflineDownloads.blockBytes+1024,hold:hold));
    manager.enqueueBatch([(fixture,'1:1:1'),(fixture,'1:1:2')]);
    await until(()=>manager.active?.received==OfflineDownloads.blockBytes);
    manager.pauseAll();
    await until(()=>manager.active==null);
    expect(manager.jobs.every((j)=>j.status==OfflineStatus.paused),isTrue);
    hold=false;
    manager.resumeAll();
    await until(()=>manager.active==null&&manager.jobs.every((j)=>j.status==OfflineStatus.complete));
    manager.dispose();
  });
  testWidgets('paused downloads without bytes do not show a running progress indicator', (tester) async {
    final manager = OfflineDownloads(root, transfer: () => FakeTransfer());
    manager.suspend();
    manager.enqueue(fixture);
    await tester.pumpWidget(MaterialApp(home: OfflinePage(manager: manager, play: (_, _) async {})));
    expect(find.text('Paused'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    manager.dispose();
  });
  test('transient range failure retries without accepting unverified bytes',()async{
    var calls=0;
    final result=await retryOfflineRange(()async{
      if(++calls<3)throw TimeoutException('fixture deadline');
      return Uint8List.fromList([1,2,3]);
    },()=>false,delay:(_)async{});
    expect(result,[1,2,3]);
    expect(calls,3);
    calls=0;
    await expectLater(retryOfflineRange(()async{
      calls++;throw const OfflineException('Invalid media byte range response.');
    },()=>false,delay:(_)async{}),throwsA(isA<OfflineException>()));
    expect(calls,1);
    var closed=false;
    calls=0;
    await expectLater(retryOfflineRange(()async{
      calls++;throw TimeoutException('fixture deadline');
    },()=>closed,delay:(_)async{closed=true;}),throwsA(isA<OfflineException>()));
    expect(calls,1);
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

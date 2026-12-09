import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ismegg_desktop/desktop_updates.dart';
import 'package:ismegg_desktop/desktop_update_dialog.dart';

void main(){
  final bytes=[77,90,1,2,3,4];
  final digest=sha256.convert(bytes).toString();
  DesktopRelease? release({String? hash,int? size})=>DesktopUpdates.select([
    {'tag_name':'desktop-v0.1.1','draft':false,'prerelease':false,'assets':[
      {'name':'ismegg-desktop-setup.exe','digest':hash,'size':size,
        'browser_download_url':'https://untrusted.invalid/setup.exe'},
    ]},
  ],'0.1.0');

  test('only newer stable desktop installer with valid digest is downloadable',(){
    final result=release(hash:'sha256:$digest',size:bytes.length)!;
    expect(result.verifiedDownload,isTrue);
    expect(result.installerUrl.host,'github.com');
    expect(result.installerUrl.path,endsWith('/desktop-v0.1.1/ismegg-desktop-setup.exe'));
    expect(release(hash:null,size:bytes.length)!.verifiedDownload,isFalse);
    expect(release(hash:'sha256:$digest',size:DesktopUpdates.maxInstallerBytes+1)!.verifiedDownload,isFalse);
    expect(DesktopUpdates.trustedDownload(Uri.parse('http://github.com/a')),isFalse);
    expect(DesktopUpdates.trustedDownload(Uri.parse('https://github.com.evil.invalid/a')),isFalse);
    expect(DesktopUpdates.trustedDownload(Uri.parse('https://release-assets.githubusercontent.com/a')),isTrue);
  });

  test('combined release selects Windows asset but ignores APK-only releases',(){
    final result=DesktopUpdates.select([
      {'tag_name':'v0.4.0','draft':false,'prerelease':false,'assets':[{'name':'isme.apk'},{'name':'update.json'}]},
      {'tag_name':'v0.3.0','draft':false,'prerelease':false,'assets':[
        {'name':'isme.apk'},{'name':'update.json'},
        {'name':'ismegg-desktop-setup.exe','size':bytes.length,'digest':'sha256:$digest'},
      ]},
    ],'0.1.0')!;
    expect(result.version,'0.3.0');
    expect(result.verifiedDownload,isTrue);
    expect(result.installerUrl.path,endsWith('/v0.3.0/ismegg-desktop-setup.exe'));
  });
  test('success only after an actual version increase',(){
    expect(DesktopUpdates.isUpgrade(null,'0.1.1'),isFalse);
    expect(DesktopUpdates.isUpgrade('0.1.1','0.1.1'),isFalse);
    expect(DesktopUpdates.isUpgrade('0.1.1','0.1.0'),isFalse);
    expect(DesktopUpdates.isUpgrade('0.1.1','0.1.2'),isTrue);
    expect(DesktopUpdates.isUpgrade('0.9.0','0.10.0'),isTrue);
  });

  group('installer transfer',(){
    late Directory temp;
    setUp(()async{temp=await Directory.systemTemp.createTemp('ismegg-update-');});
    tearDown(()async{if(await temp.exists())await temp.delete(recursive:true);});
    test('streams approved file and verifies hash',()async{
      final client=MockClient((request)async{
        expect(request.url.host,'github.com');
        return http.Response.bytes(bytes,200);
      });
      addTearDown(client.close);
      final file=await DesktopUpdates.download(release(hash:'sha256:$digest',size:bytes.length)!,
        temp,client:client,progress:(received,total){expect(received,lessThanOrEqualTo(total));},cancelled:()=>false);
      expect(await file.readAsBytes(),bytes);
    });
    test('checksum mismatch removes rejected installer',()async{
      final client=MockClient((_)async=>http.Response.bytes([77,90,0,0,0,0],200));
      addTearDown(client.close);
      await expectLater(DesktopUpdates.download(release(hash:'sha256:$digest',size:bytes.length)!,
        temp,client:client,progress:(_,__) {},cancelled:()=>false),throwsStateError);
      expect(await temp.list().toList(),isEmpty);
    });
    test('untrusted redirect is never followed',()async{
      var requests=0;
      final client=MockClient((_)async{requests++;return http.Response('',302,
        headers:{'location':'https://untrusted.invalid/setup.exe'});});
      addTearDown(client.close);
      await expectLater(DesktopUpdates.download(release(hash:'sha256:$digest',size:bytes.length)!,
        temp,client:client,progress:(_,__) {},cancelled:()=>false),throwsStateError);
      expect(requests,1);
    });
    test('cancel before request prevents file creation',()async{
      final client=MockClient((_)async=>throw StateError('unexpected request'));
      addTearDown(client.close);
      await expectLater(DesktopUpdates.download(release(hash:'sha256:$digest',size:bytes.length)!,
        temp,client:client,progress:(_,__) {},cancelled:()=>true),throwsStateError);
      expect(await temp.list().toList(),isEmpty);
    });
    test('cleanup only touches the designated installer',()async{
      final file=File('${temp.path}${Platform.pathSeparator}ismegg-desktop-setup.exe');
      await file.writeAsBytes(bytes);
      expect(await DesktopUpdates.cleanInstaller(file.path),isTrue);
      expect(await temp.exists(),isFalse);
    });
  });
  testWidgets('required update has no skip and cannot be dismissed by system back',(tester)async{
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>TextButton(
      onPressed:()=>showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
        DesktopUpdateDialog(release:release(hash:'sha256:$digest',size:bytes.length)!,canInstall:false)),
      child:const Text('Open')))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Update required'),findsOneWidget);
    expect(find.text('Later'),findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DesktopUpdateDialog),findsOneWidget);
  });
  testWidgets('success dialog shows actual version and acknowledges on continue',(tester)async{
    var acknowledged=false;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>TextButton(
      onPressed:()=>showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>
        DesktopUpdateSuccessDialog(version:'0.1.1',acknowledge:()async{acknowledged=true;})),
      child:const Text('Open')))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text("You're up to date!"),findsOneWidget);
    expect(find.text('Successfully updated to v0.1.1'),findsOneWidget);
    expect(acknowledged,isFalse);
    await tester.tap(find.text('Continue watching'));
    await tester.pumpAndSettle();
    expect(acknowledged,isTrue);
    expect(find.byType(DesktopUpdateSuccessDialog),findsNothing);
  });
}

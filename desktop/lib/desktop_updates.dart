import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class DesktopRelease {
  const DesktopRelease(this.version,this.url,{this.bytes,this.sha256Hex,this.tag});
  final String? tag;
  final String version;
  final Uri url;
  final int? bytes;
  final String? sha256Hex;
  bool get verifiedDownload=>bytes!=null&&bytes!>0&&bytes!<=DesktopUpdates.maxInstallerBytes&&
    sha256Hex!=null&&RegExp(r'^[a-f0-9]{64}$').hasMatch(sha256Hex!);
  Uri get installerUrl=>Uri.https('github.com',
    '/bastilavarias/isme.gg/releases/download/${tag??'desktop-v$version'}/ismegg-desktop-setup.exe');
}
abstract final class DesktopUpdates {
  static const version=String.fromEnvironment('ISME_DESKTOP_VERSION',defaultValue:'0.1.0');
  static const publicBuild=!kDebugMode&&bool.fromEnvironment('ISME_DESKTOP_PUBLIC_BUILD');
  // Optional pinned Authenticode signer, provisioned only by release CI.
  static const signer=String.fromEnvironment('ISME_DESKTOP_SIGNER');
  static const maxInstallerBytes=1024*1024*1024;
  static const acknowledgedKey='desktop.update.acknowledgedVersion';
  static const pendingInstallerKey='desktop.update.pendingInstaller';
  static const requiredVersionKey='desktop.update.requiredVersion';
  static List<int>? parseVersion(String value){
    final match=RegExp(r'^([0-9]{1,5})\.([0-9]{1,5})\.([0-9]{1,5})$').firstMatch(value);
    return match==null?null:[for(var i=1;i<=3;i++)int.parse(match[i]!)];
  }
  static int compare(List<int> a,List<int> b){
    for(var i=0;i<3;i++){final result=a[i].compareTo(b[i]);if(result!=0)return result;}
    return 0;
  }
  static bool isUpgrade(String? previous,String current){
    final old=previous==null?null:parseVersion(previous), now=parseVersion(current);
    return old!=null&&now!=null&&compare(now,old)>0;
  }
  static DesktopRelease? select(List<dynamic> rows,String current){
    final installed=parseVersion(current);
    if(installed==null)return null;
    DesktopRelease? best;
    for(final row in rows){
      if(row is! Map||row['draft']!=false||row['prerelease']!=false)continue;
      final tag=row['tag_name']?.toString()??'';
      final combined=tag.startsWith('v');
      if(!combined&&!tag.startsWith('desktop-v'))continue;
      final value=tag.substring(combined?1:9),parsed=parseVersion(value);
      if(parsed==null||compare(parsed,installed)<=0)continue;
      final assets=row['assets'];
      if(assets is! List)continue;
      // Combined tags must have the Android assets as well. Legacy
      // desktop-only tags remain supported; APK-only releases are ignored.
      if(combined&&!['isme.apk','update.json'].every((name)=>
        assets.any((a)=>a is Map&&a['name']==name)))continue;
      final installers=assets.where((a)=>a is Map&&a['name']=='ismegg-desktop-setup.exe').toList();
      if(installers.length!=1)continue;
      final asset=installers.single as Map;
      final digest=asset['digest'];
      final hash=digest is String&&RegExp(r'^sha256:[a-fA-F0-9]{64}$').hasMatch(digest)
        ?digest.substring(7).toLowerCase():null;
      final size=asset['size'];
      if(best!=null&&compare(parsed,parseVersion(best.version)!)<=0)continue;
      best=DesktopRelease(value,Uri.https('github.com','/bastilavarias/isme.gg/releases/tag/$tag'),
        bytes:size is int?size:null,sha256Hex:hash,tag:tag);
    }
    return best;
  }
  static Future<DesktopRelease?> check({http.Client? client})async{
    if(!publicBuild)return null;
    final own=client==null;
    final api=client??http.Client();
    try{
      final response=await api.get(Uri.https('api.github.com','/repos/bastilavarias/isme.gg/releases',
        {'per_page':'30'}),headers:{'Accept':'application/vnd.github+json'}).timeout(const Duration(seconds:12));
      if(response.statusCode!=200||response.bodyBytes.length>3*1024*1024)throw StateError('Update check unavailable');
      final data=jsonDecode(response.body);
      if(data is! List)throw StateError('Invalid release response');
      return select(data,version);
    }finally{if(own)api.close();}
  }

  static bool trustedDownload(Uri uri)=>uri.scheme=='https'&&uri.userInfo.isEmpty&&uri.port==443&&
    const {'github.com','release-assets.githubusercontent.com','objects.githubusercontent.com',
      'github-releases.githubusercontent.com'}.contains(uri.host);

  /// No remote-supplied executable path, shell command or redirect to another origin.
  static Future<File> download(DesktopRelease release,Directory directory,
      {required http.Client client,required void Function(int,int) progress,
      required bool Function() cancelled})async{
    if(!release.verifiedDownload||parseVersion(release.version)==null)throw StateError('Missing trusted installer digest');
    var uri=release.installerUrl;
    http.StreamedResponse? response;
    for(var redirect=0;redirect<=5;redirect++){
      if(cancelled())throw StateError('Update cancelled');
      if(!trustedDownload(uri))throw StateError('Untrusted installer host');
      final request=http.Request('GET',uri)..followRedirects=false;
      response=await client.send(request).timeout(const Duration(seconds:30));
      if(!const [301,302,303,307,308].contains(response.statusCode))break;
      final next=response.headers['location'];
      // Cancel rather than buffer an untrusted redirect body.
      final subscription=response.stream.listen(null);
      await subscription.cancel();
      if(next==null||redirect==5)throw StateError('Invalid installer redirect');
      uri=uri.resolve(next);
    }
    final expected=release.bytes!;
    if(response==null||response.statusCode!=200||
      (response.contentLength!=null&&response.contentLength!=expected)){
      throw StateError('Installer response invalid');
    }
    final file=File('${directory.path}${Platform.pathSeparator}ismegg-desktop-setup.exe');
    final sink=file.openWrite();
    var received=0;
    try{
      await for(final chunk in response.stream.timeout(const Duration(seconds:30))){
        if(cancelled())throw StateError('Update cancelled');
        received+=chunk.length;
        if(received>expected)throw StateError('Installer exceeds expected size');
        sink.add(chunk);
        // Bound outstanding writes instead of accumulating the whole installer in memory.
        await sink.flush();
        progress(received,expected);
      }
      await sink.close();
      if(cancelled()||received!=expected)throw StateError('Incomplete installer');
      final actual=await sha256.bind(file.openRead()).first;
      if(actual.toString()!=release.sha256Hex)throw StateError('Installer checksum mismatch');
      return file;
    }catch(_){
      try{await sink.close();}catch(_){}
      if(await file.exists())await file.delete();
      rethrow;
    }
  }

  static bool get installedWindows{
    if(!Platform.isWindows||!publicBuild)return false;
    final dir=File(Platform.resolvedExecutable).parent;
    return dir.listSync().whereType<File>().any((f)=>RegExp(r'^unins[0-9]{3}\.exe$',caseSensitive:false)
      .hasMatch(f.uri.pathSegments.last));
  }
  static Future<void> verifySigner(File file)async{
    if(signer.isEmpty)return;
    if(!RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(signer))throw StateError('Invalid signer pin');
    final result=await Process.run('powershell.exe',['-NoProfile','-NonInteractive','-Command',
      r'$s=Get-AuthenticodeSignature -LiteralPath $env:ISME_UPDATE_FILE; if ($s.Status -eq "Valid" -and $s.SignerCertificate.Thumbprint -eq $env:ISME_UPDATE_SIGNER) { exit 0 }; exit 1'],
      environment:{'ISME_UPDATE_FILE':file.path,'ISME_UPDATE_SIGNER':signer}).timeout(const Duration(seconds:30));
    if(result.exitCode!=0)throw StateError('Installer signature verification failed');
  }
  /// Delete only the exact temporary installer recorded by this app. Never
  /// recursively delete a path supplied by local preferences.
  static Future<bool> cleanInstaller(String path)async{
    try{
      final file=File(path).absolute, folder=file.parent;
      String normalize(String s){
        final trimmed=s.replaceFirst(RegExp(r'[/\\]+$'),'');
        return Platform.isWindows?trimmed.toLowerCase():trimmed;
      }
      if(normalize(folder.parent.path)!=normalize(Directory.systemTemp.absolute.path)||
          !folder.uri.pathSegments.where((s)=>s.isNotEmpty).last.startsWith('ismegg-update-')||
          file.uri.pathSegments.last!='ismegg-desktop-setup.exe')return false;
      if(await FileSystemEntity.type(folder.path,followLinks:false)==FileSystemEntityType.link)return false;
      if(await FileSystemEntity.type(file.path,followLinks:false)==FileSystemEntityType.link)return false;
      if(await file.exists())await file.delete();
      if(await folder.exists())await folder.delete();
      return true;
    }catch(_){return false;}
  }
  static Future<void> launchInstaller(File file)async{
    if(!installedWindows)throw StateError('Installer-managed Windows build required');
    await verifySigner(file);
    // No silent execution of unsigned packages. The user sees the installer.
    await Process.start(file.path,[
      '/ISMEUPDATE=1','/NORESTART','/DIR=${File(Platform.resolvedExecutable).parent.path}',
      if(signer.isNotEmpty)'/SILENT',
    ],mode:ProcessStartMode.detached,runInShell:false);
  }
}

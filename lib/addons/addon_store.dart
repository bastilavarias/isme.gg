import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'addon_package.dart';

class AddonLaunch {
  final String version, html;
  final bool trial;
  const AddonLaunch(this.version, this.html, this.trial);
}

class AddonStore {
  static const _stateKey = 'isme-addons-beta-v1';
  static final instance = AddonStore();
  final http.Client _client = http.Client();
  Future<void>? _checking;
  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();
  Future<Map<String,dynamic>> _state() async {
    final raw = (await _prefs).getString(_stateKey);
    if (raw == null) return {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String,dynamic>) throw const FormatException('Invalid add-on state');
    return decoded;
  }
  Future<void> _save(Map<String,dynamic> state) async {
    if (!await (await _prefs).setString(_stateKey,jsonEncode(state))) throw StateError('Could not save add-on state');
  }
  Future<Directory> _directory() async => Directory('${(await getApplicationSupportDirectory()).path}/addons/music').create(recursive:true);
  Future<File> _file(String version) async {
    if (!validAddonVersion(version)) throw const FormatException('Invalid version');
    return File('${(await _directory()).path}/$version.json');
  }
  Future<Uint8List> _fetch(String url,int limit) async {
    final request = http.Request('GET',Uri.parse(url));
    if (url == addonRegistryUrl) request.headers['Cache-Control'] = 'no-cache';
    final response = await _client.send(request).timeout(const Duration(seconds:20));
    if (response.statusCode != 200 || (response.contentLength ?? 0)>limit) {
      final subscription = response.stream.listen((_){}); await subscription.cancel();
      throw const FormatException('Add-on download unavailable');
    }
    final out = BytesBuilder(copy:false);
    await for(final chunk in response.stream.timeout(const Duration(seconds:20))) {
      if(out.length+chunk.length>limit) throw const FormatException('Add-on download too large');
      out.add(chunk);
    }
    return out.takeBytes();
  }
  Future<String?> installedVersion() async {
    final s=await _state(); return (s['active']??s['pending']) as String?;
  }
  Future<String?> pendingVersion() async => (await _state())['pending'] as String?;

  // Only installed add-ons are checked automatically. Explicit Install opts in.
  Future<void> check({bool install=false}) {
    final running=_checking; if(running!=null)return running;
    final next=_check(install:install).whenComplete(()=>_checking=null);
    _checking=next;return next;
  }
  Future<void> _check({required bool install}) async {
    final state=await _state();
    if(state['active']==null && state['pending']==null && !install)return;
    // Retire the unapproved provider-switch package without clearing library data.
    if(state['pending']==retiredMusicVersion||state['trying']==retiredMusicVersion){
      if(state['pending']==retiredMusicVersion)state.remove('pending');
      if(state['trying']==retiredMusicVersion)state.remove('trying');
      await _save(state);
    }
    if(state['pending']!=null)return;
    final raw=utf8.decode(await _fetch(addonRegistryUrl,maxRegistryBytes));
    final manifest=await AddonPackage.verifyRegistry(raw);
    if(manifest.version==retiredMusicVersion)throw const FormatException('Music correction required. Check for updates.');
    final active=state['active'] as String?, rejected=state['rejected'] as String?;
    if(active!=null&&compareAddonVersions(manifest.version,active)<=0)return;
    if(rejected!=null&&compareAddonVersions(manifest.version,rejected)<=0) {
      if(install)throw const FormatException('This beta package previously failed. Wait for a newer version.');
      return;
    }
    final bytes=await _fetch(manifest.url,manifest.size);
    manifest.open(bytes);
    final file=await _file(manifest.version);
    final temp=File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode({'registry':raw,'zip':base64Encode(bytes)}),flush:true);
    await temp.rename(file.path);
    state['pending']=manifest.version;
    await _save(state);
  }

  Future<AddonLaunch> _open(String version,bool trial) async {
    if(version==retiredMusicVersion)throw const FormatException('Music 0.0.9 is retired. Update to restore YouTube.');
    final file=await _file(version);
    if(await file.length()>maxAddonBytes*2+maxRegistryBytes*2)throw const FormatException('Stored package too large');
    final data=jsonDecode(await file.readAsString()) as Map<String,dynamic>;
    final manifest=await AddonPackage.verifyRegistry(data['registry'] as String);
    if(manifest.version!=version)throw const FormatException('Stored version mismatch');
    return AddonLaunch(version,manifest.open(base64Decode(data['zip'] as String)),trial);
  }
  Future<AddonLaunch> launch() async {
    final running=_checking;if(running!=null)await running;
    final s=await _state();
    if(s['trying']!=null) {
      s['rejected']=s['trying'];s.remove('trying');s.remove('pending');await _save(s);
    }
    final pending=s['pending'] as String?;
    if(pending!=null) {
      try {
        final candidate=await _open(pending,true);
        s['trying']=pending;await _save(s);return candidate;
      }catch(_) {s['rejected']=pending;s.remove('pending');s.remove('trying');await _save(s);}
    }
    final active=s['active'] as String?;
    if(active==null)throw StateError('No working Music package. Check for an update.');
    if(active==retiredMusicVersion){
      // If offline, the earlier signed design is a safe fallback when cached.
      try{return await _open('0.0.8',false);}catch(_){throw StateError('Update Music to restore YouTube.');}
    }
    return _open(active,false);
  }
  Future<void> ready(AddonLaunch launch) async {
    if(!launch.trial)return;
    final s=await _state();
    if(s['trying']!=launch.version)return;
    s['active']=launch.version;s.remove('pending');s.remove('trying');await _save(s);
  }
  Future<void> reject(AddonLaunch launch) async {
    if(!launch.trial)return;
    final s=await _state();
    if(s['trying']!=launch.version)return;
    s['rejected']=launch.version;s.remove('pending');s.remove('trying');await _save(s);
  }
  Future<void> uninstall() async {
    final running=_checking;if(running!=null){try{await running;}catch(_){}}
    if(!await (await _prefs).remove(_stateKey))throw StateError('Could not remove add-on');
    final dir=await _directory();await dir.delete(recursive:true);
  }
}

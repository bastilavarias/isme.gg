import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:video_player/video_player.dart' show WebVTTCaptionFile;
import 'automatic_subtitles.dart';

class ExternalSubtitle {
  const ExternalSubtitle(this.url,this.language,this.name);
  final Uri url;
  final String language,name;
  String get label=>switch(AutomaticSubtitles.normalize(language)){
    'eng'=>'English','fil'=>'Filipino','kor'=>'Korean','jpn'=>'Japanese',
    _=>language.toUpperCase(),
  };
}

/// Same on-device external caption service and URL restrictions as Android.
class ExternalSubtitleService {
  ExternalSubtitleService({http.Client? client}):_client=client??http.Client();
  final http.Client _client;
  static bool allowed(Uri url)=>url.scheme=='https'&&url.userInfo.isEmpty&&
    (!url.hasPort||url.port==443)&&RegExp(r'^subs[0-9]+\.strem\.io$').hasMatch(url.host)&&
    url.path.startsWith('/en/download/')&&url.toString().length<1024;
  static String mediaId(String movieId,String episode){
    final id=movieId.startsWith('imdb:')?movieId.substring(5):'';
    if(!RegExp(r'^tt[0-9]{7,10}$').hasMatch(id))return '';
    if(episode.isEmpty)return id;
    return RegExp('^$id:[0-9]{1,5}:[0-9]{1,5}'+r'$').hasMatch(episode)?episode:'';
  }
  Future<String> _get(Uri url,int limit)async{
    final request=http.Request('GET',url)..followRedirects=false;
    final response=await _client.send(request).timeout(const Duration(seconds:12));
    if(response.statusCode!=200){
      await response.stream.listen(null).cancel();
      throw StateError('Subtitle service unavailable');
    }
    final bytes=<int>[];
    final clock=Stopwatch()..start();
    await for(final chunk in response.stream.timeout(const Duration(seconds:12))){
      if(bytes.length+chunk.length>limit||clock.elapsed>const Duration(seconds:20)){
        throw const FormatException('Subtitle response limit exceeded');
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes,allowMalformed:true);
  }
  Future<List<ExternalSubtitle>> tracks(String id)async{
    if(!RegExp(r'^tt[0-9]{7,10}(?::[0-9]{1,5}:[0-9]{1,5})?$').hasMatch(id))return [];
    final type=id.contains(':')?'series':'movie';
    final raw=await _get(Uri.https('opensubtitles-v3.strem.io','/subtitles/$type/$id.json'),2*1024*1024);
    final data=jsonDecode(raw);
    if(data is! Map||data['subtitles'] is! List)throw const FormatException('Invalid subtitle catalog');
    final seen=<String>{};
    final result=<ExternalSubtitle>[];
    for(final row in (data['subtitles'] as List).whereType<Map>()){
      final url=Uri.tryParse(row['url']?.toString()??'');
      final lang=row['lang']?.toString()??'';
      if(url==null||!allowed(url)||!RegExp(r'^[a-z]{2,3}$').hasMatch(lang)||!seen.add(url.toString()))continue;
      final name=(row['subtitleFileName']??'Subtitle').toString();
      result.add(ExternalSubtitle(url,lang,name.length>200?name.substring(0,200):name));
      if(result.length>=150)break;
    }
    return result;
  }
  static String parse(String raw){
    var normalized=raw.replaceFirst('\uFEFF','').replaceAll('\r\n','\n').replaceAll('\r','\n').trim();
    if(!normalized.startsWith('WEBVTT')){
      normalized='WEBVTT\n\n'+normalized.replaceAllMapped(
        RegExp(r'(\d{2}:\d{2}:\d{2}),(\d{3})'),(m)=>m[1]!+'.'+m[2]!);
    }
    normalized+='\n\n';
    final file=WebVTTCaptionFile(normalized);
    if(file.captions.isEmpty)throw const FormatException('No readable subtitle cues');
    return normalized;
  }
  Future<String> download(ExternalSubtitle track)async{
    if(!allowed(track.url))throw const FormatException('Subtitle URL rejected');
    return parse(await _get(track.url,768*1024));
  }
  void close()=>_client.close();
}

/// Fetch external captions independently of embedded-track discovery, then
/// attach validated subtitle text to the existing decoder.
class ExternalSubtitleSession extends ChangeNotifier{
  ExternalSubtitleSession(this.service,this.embedded);
  final ExternalSubtitleService service;
  final AutomaticSubtitles embedded;
  List<ExternalSubtitle> tracks=[];
  final _cache=<Uri,String>{};
  String? localName;
  ExternalSubtitle? selected;
  String language='auto',_id='';
  String? error;
  bool loading=false,selecting=false,_disposed=false;
  int _generation=0,_revision=0;
  Future<void>? _lookup;
  int get generation=>_generation;
  void _notify(){if(!_disposed)notifyListeners();}
  bool _valid(int g,int r)=>!_disposed&&g==_generation&&r==_revision;
  static List<ExternalSubtitle> candidates(List<ExternalSubtitle> rows,String language){
    final preferred=language=='auto'?'eng':AutomaticSubtitles.normalize(language);
    return <ExternalSubtitle>[
      ...rows.where((t)=>AutomaticSubtitles.normalize(t.language)==preferred),
      ...rows.where((t)=>AutomaticSubtitles.normalize(t.language)=='eng'&&preferred!='eng'),
      ...rows.where((t)=>!{preferred,'eng'}.contains(AutomaticSubtitles.normalize(t.language))),
    ];
  }
  void reset(){
    _generation++;_revision++;_lookup=null;_id='';tracks=[];_cache.clear();
    localName=null;selected=null;error=null;loading=false;selecting=false;_notify();
  }
  void start(String id,{String preference='auto'}){
    reset();_id=id;language=preference;
    final g=_generation,r=_revision;
    if(id.isNotEmpty)unawaited(_loadAndAuto(g,r,preference!='off'));
  }
  Future<void> _loadAndAuto(int g,int r,bool auto)async{
    await discover();
    if(auto&&_valid(g,r))await _auto(g,r);
  }
  Future<void> discover(){
    if(_id.isEmpty||_disposed)return Future.value();
    return _lookup??=_discover(_generation,_id);
  }
  Future<void> _discover(int g,String id)async{
    loading=true;error=null;_notify();
    try{
      final result=await service.tracks(id);
      if(_disposed||g!=_generation)return;
      tracks=result;
    }catch(_){
      if(!_disposed&&g==_generation)error='Could not load external subtitles.';
    }finally{
      if(!_disposed&&g==_generation){loading=false;_lookup=null;_notify();}
    }
  }
  Future<void> _auto(int g,int r)async{
    if(language=='off')return;
    // Android tries external tracks first. Embedded subtitles remain a fallback.
    for(final candidate in candidates(tracks,language).take(3)){
      if(!_valid(g,r))return;
      if(await _apply(candidate,g,r))return;
    }
    if(_valid(g,r)&&tracks.isNotEmpty){error='Automatic external subtitle loading failed. Choose another track.';_notify();}
  }
  Future<bool> _apply(ExternalSubtitle track,int g,int r)async{
    if(!_valid(g,r))return false;
    selecting=true;_notify();
    try{
      final file=_cache[track.url]??await service.download(track);
      if(!_valid(g,r))return false;
      if(_cache.length>=4&&!_cache.containsKey(track.url))_cache.remove(_cache.keys.first);
      _cache[track.url]=file;
      await embedded.selectExternal(SubtitleTrack.data(file,title:track.label,language:track.language));
      if(!_valid(g,r))return false;
      selected=track;localName=null;return true;
    }catch(_){return false;}
    finally{if(_valid(g,r)){selecting=false;_notify();}}
  }
  Future<void> selectExternal(ExternalSubtitle track)async{
    final g=_generation,r=++_revision;
    if(!await _apply(track,g,r)&&_valid(g,r)){
      throw StateError('Could not load this subtitle. Try another track.');
    }
  }
  Future<void> selectEmbedded(String id)async{
    final g=_generation,r=++_revision;
    selecting=false;selected=null;localName=null;_notify();
    await embedded.select(id);
    if(id=='auto'&&_valid(g,r)){
      if(language=='off')language='auto';
      if(tracks.isEmpty)await discover();
      if(_valid(g,r))await _auto(g,r);
    }
  }
  Future<void> openLocal()async{
    final g=_generation,r=++_revision;
    selecting=false;_notify();
    final file=await openFile(acceptedTypeGroups:const [XTypeGroup(label:'Subtitles',extensions:['srt','vtt'])]);
    if(file==null||!_valid(g,r))return;
    if(await file.length()>768*1024)throw const FormatException('Subtitle file too large');
    final data=await file.readAsBytes();
    if(data.length>768*1024)throw const FormatException('Subtitle file too large');
    final text=ExternalSubtitleService.parse(utf8.decode(data,allowMalformed:true));
    if(!_valid(g,r))return;
    await embedded.selectExternal(SubtitleTrack.data(text,title:file.name));
    if(!_valid(g,r))return;
    selected=null;localName=file.name;selecting=false;_notify();
  }
  @override void dispose(){_disposed=true;_generation++;_revision++;service.close();super.dispose();}
}

class DesktopSubtitleButton extends StatelessWidget{
  const DesktopSubtitleButton({super.key,required this.player,required this.session});
  final Player player;
  final ExternalSubtitleSession session;
  Future<void> show(BuildContext context)async{
    final generation=session.generation;
    final action=await showDialog<Future<void> Function()>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Subtitles'),
      content:SizedBox(width:520,height:420,child:ListenableBuilder(listenable:session,builder:(context,_){
        void choose(Future<void> Function() action)=>Navigator.of(ctx).pop(action);
        return StreamBuilder<Tracks>(stream:player.stream.tracks,initialData:player.state.tracks,builder:(context,snapshot){
          final embedded=(snapshot.data?.subtitle??[]).where((t)=>t.id!='auto'&&t.id!='no').toList();
          final current=player.state.track.subtitle.id;
          return ListView(children:[
            ListTile(title:const Text('Automatic'),leading:const Icon(Icons.auto_awesome),
              onTap:()=>choose(()=>session.selectEmbedded('auto'))),
            ListTile(title:const Text('Off'),leading:const Icon(Icons.closed_caption_disabled),
              onTap:()=>choose(()=>session.selectEmbedded('no'))),
            ListTile(title:const Text('Open subtitle file'),subtitle:session.localName==null?null:Text(session.localName!),
              leading:const Icon(Icons.folder_open),onTap:()=>choose(session.openLocal)),
            const Divider(),
            const Padding(padding:EdgeInsets.all(12),child:Text('Embedded subtitles',style:TextStyle(fontWeight:FontWeight.bold))),
            if(embedded.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('No embedded tracks in this video.')),
            for(final t in embedded)ListTile(
              title:Text([t.title,t.language].whereType<String>().where((s)=>s.isNotEmpty).join(' · ').trim().isEmpty?'Track '+t.id:
                [t.title,t.language].whereType<String>().where((s)=>s.isNotEmpty).join(' · ')),
              trailing:session.selected==null&&current==t.id?const Icon(Icons.check):null,
              onTap:()=>choose(()=>session.selectEmbedded(t.id))),
            const Divider(),
            const Padding(padding:EdgeInsets.all(12),child:Text('External subtitles · OpenSubtitles',style:TextStyle(fontWeight:FontWeight.bold))),
            if(session.loading)const LinearProgressIndicator(),
            if(session.selecting)const Padding(padding:EdgeInsets.all(12),child:Text('Loading subtitle…')),
            if(session.error!=null)ListTile(title:Text(session.error!),trailing:TextButton(onPressed:()=>unawaited(session.discover()),child:const Text('Retry'))),
            if(!session.loading&&session.error==null&&session.tracks.isEmpty)
              const Padding(padding:EdgeInsets.all(12),child:Text('No external subtitles found for this title.')),
            for(final t in ExternalSubtitleSession.candidates(session.tracks,session.language))ListTile(
              title:Text(t.label),subtitle:Text(t.name,maxLines:2,overflow:TextOverflow.ellipsis),
              trailing:session.selected?.url==t.url?const Icon(Icons.check):null,
              onTap:()=>choose(()=>session.selectExternal(t))),
          ]);
        });
      })),
      actions:[TextButton(onPressed:()=>Navigator.of(ctx).pop(),child:const Text('Close'))]));
    if(action==null||!context.mounted||generation!=session.generation)return;
    try{await action();}
    catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content:Text('Subtitle selection failed. Try another track.')));}
  }
  @override Widget build(BuildContext context)=>IconButton(tooltip:'Subtitles',
    icon:const Icon(Icons.closed_caption_outlined),onPressed:()=>unawaited(show(context)));
}

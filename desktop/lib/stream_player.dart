import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:ismegg/design.dart';
import 'package:ismegg/app_preferences.dart';
import 'package:ismegg/engine.dart';
import 'package:ismegg/media_identity.dart';
import 'package:ismegg/next_episode.dart';
import 'package:ismegg/playback_mascot.dart';
import 'package:ismegg/minimal_playback_loading.dart';
import 'package:ismegg/playback_selection.dart';
import 'package:ismegg/player_quality.dart';
import 'package:ismegg/playback_recovery.dart';
import 'package:ismegg/playback_core.dart';
import 'package:ismegg/source_reports.dart';
import 'package:ismegg/source_health.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'native_engine.dart';
import 'episode_model.dart';
import 'playback_tracks.dart';
import 'library_store.dart';
import 'playback_preferences.dart';
import 'automatic_subtitles.dart';
import 'external_subtitles.dart';

class DesktopStreamPlayer extends StatefulWidget {
  final Movie movie;
  final SharedPreferences prefs;
  final DesktopLibrary? library;
  final String episode;
  final Future<List<DesktopEpisode>> Function()? loadEpisodes;
  const DesktopStreamPlayer({super.key,required this.movie,required this.prefs,this.library,this.episode='',this.loadEpisodes});
  @override State<DesktopStreamPlayer> createState()=>_DesktopStreamPlayerState();
}
class _DesktopStreamPlayerState extends State<DesktopStreamPlayer>{
  late final DesktopLibrary library=widget.library??DesktopLibrary.legacy(widget.prefs);
  late final Player player;
  late final AutomaticSubtitles subtitles;
  late final AutomaticAudio audio;
  late final ExternalSubtitleSession externalSubtitles;
  late final VideoController video;
  DesktopNativeEngine? engine;
  Timer? poll,countdown;
  int countdownSeconds=0;
  Map<String,dynamic> latestMetrics={};
  int? nativeReadyMs,decoderOpenMs,playRequestMs;
  ActivePlaybackSource? activePlaybackSource;
  StreamSubscription<Duration>? progress;
  StreamSubscription<String>? errors;
  StreamSubscription<bool>? completion;
  late String activeEpisode=widget.episode;
  List<DesktopEpisode> episodes=[];
  Future<void>? episodeLookup;
  String preparedEpisode='';
  bool preparingNext=false;
  Future<void> historyWrites=Future.value();
  DesktopEpisode? get nextEpisode{
    final next=nextDesktopEpisode(episodes,activeEpisode);
    return next!=null&&airDateHasPassed(next.airDate,DateTime.now())?next:null;
  }
  bool get autoplay=>widget.prefs.getBool('desktop.autoplayNext')??true;
  bool ready=false,polling=false,opening=false,explicitSource=false,qualitySwitching=false,introSkipped=false,showSkipIntro=false;
  static final _sourceHealth=SourceHealth();
  final playbackCore=PlaybackCore(health:_sourceHealth);
  RecoveryBudget get recovery=>playbackCore.recovery;
  DateTime? recoveryDeadline;
  bool get withinRecoveryDeadline=>recoveryDeadline==null||DateTime.now().isBefore(recoveryDeadline!);
  int source=0,generation=0;
  String status='resolving';
  String message='Finding a compatible source';
  List<dynamic> sources=[];
  String? requestedQuality;
  bool settingsOpen=false,fillPicture=false,wantsPlayback=true;
  int peers=0,percent=0;
  int lastSaved=0;
  String get resumeKey=>'desktop.resume.${widget.movie.id}:$activeEpisode';
  String get displayTitle{
    final parts=activeEpisode.split(':');
    return parts.length==3?'${widget.movie.title} · S${parts[1]} E${parts[2]}':widget.movie.title;
  }
  @override void initState(){
    super.initState();
    player=Player();video=VideoController(player);
    subtitles=AutomaticSubtitles.forPlayer(player);
    audio=AutomaticAudio(player);
    externalSubtitles=ExternalSubtitleSession(ExternalSubtitleService(),subtitles);
    errors=player.stream.error.listen((error){
      if(mounted&&ready&&!opening)unawaited(fail(generation,'Playback failed. Try another source.',cause:error));
    });
    progress=player.stream.position.listen((position){
      if(ready&&playbackCore.progress.observe(position,playing:player.state.playing)){
        playbackCore.record(sources,source,successful:true);
      }
      if(ready){
        final dur=player.state.duration;
        final canSkip=SkipIntroPolicy.visible(
          episodic:activeEpisode.isNotEmpty,position:position,duration:dur,dismissed:introSkipped);
        if(canSkip!=showSkipIntro&&mounted)setState(()=>showSkipIntro=canSkip);
        final cur=engine;
        if(cur!=null&&NextEpisodeGate.withinPrebufferWindow(position,dur)){
          unawaited(prepareNext(generation,cur));
        }
      }
      if(!ready||(position.inSeconds-lastSaved).abs()<10)return;
      lastSaved=position.inSeconds;
      unawaited(saveResume());
    });
    completion=player.stream.completed.listen((done){
      if(done&&mounted&&ready&&!opening)unawaited(completePlayback(generation));
    });
    episodeLookup=lookupEpisodes();
    unawaited(begin(0));
  }
  Future<void> lookupEpisodes()async{
    final load=widget.loadEpisodes;
    if(load==null||activeEpisode.isEmpty)return;
    try{
      final list=await load().timeout(const Duration(seconds:18));
      if(!mounted)return;
      setState(()=>episodes=list);
      final current=engine;
      if(ready&&current!=null)unawaited(prepareNext(generation,current));
    }catch(_){/* Episode metadata failure must not interrupt the current video. */}
  }
  Future<void> prepareNext(int gen,DesktopNativeEngine current)async{
    final next=nextEpisode;
    if(!mounted||gen!=generation||!ready||next==null||
       preparingNext||preparedEpisode==next.id)return;
    preparingNext=true;
    try{
      final result=await current.request('/api/prepare-next',body:{
        'id':widget.movie.id,'title':widget.movie.title,
        'episode':activeEpisode,'next':next.id,'releaseDate':next.airDate,
      });
      if(mounted&&gen==generation&&result['accepted']==true)preparedEpisode=next.id;
    }catch(_){/* Preparation is optional; normal start remains available. */}
    finally{preparingNext=false;}
  }
  Future<void> saveResume({bool completed=false,DesktopEpisode? continueWith})async{
    final movie=widget.movie;
    final key=resumeKey;
    final episode=activeEpisode;
    final position=lastSaved;
    // Store the decoder's real duration for watch-history UI; no change to playback.
    final duration=player.state.duration.inSeconds;
    final finished=completed;
    historyWrites=historyWrites.then((_)async{
    try{
      final rows=library.getStringList('desktop.watched.v1')??[];
      final encoded=jsonEncode(movie.toJson());
      final remaining=rows.where((row){
        try{return (jsonDecode(row) as Map)['id']!=movie.id;}catch(_){return false;}
      });
      await library.apply({
        key:finished?0:position,
        if(duration>0)'desktop.duration.${movie.id}:$episode':duration,
        'desktop.watched.v1':[
          if((!finished&&position>0)||(finished&&continueWith!=null))encoded,...remaining
        ].take(30).toList(),
        if(episode.isNotEmpty)'desktop.lastEpisode.${movie.id}':
          finished?continueWith?.id:episode,
      });
    }catch(_){/* Playback must remain usable if local preferences fail. */}
    });
    await historyWrites;
  }
  Future<void> completePlayback(int gen)async{
    if(!mounted||gen!=generation||!ready||opening)return;
    final completionGen=++generation;
    externalSubtitles.reset();
    poll?.cancel();
    unawaited(subtitles.stop());unawaited(audio.stop());
    lastSaved=player.state.duration.inSeconds;
    setState((){ready=false;opening=true;status='completed';message='Playback finished';});
    await episodeLookup;
    if(!mounted||completionGen!=generation)return;
    final next=nextEpisode;
    await saveResume(completed:true,continueWith:next);
    if(!mounted||completionGen!=generation)return;
    if(autoplay&&next!=null){
      setState((){opening=false;countdownSeconds=8;});
      countdown=Timer.periodic(const Duration(seconds:1),(timer){
        if(!mounted||completionGen!=generation){timer.cancel();return;}
        if(countdownSeconds<=1){
          timer.cancel();setState(()=>countdownSeconds=0);
          unawaited(begin(0,episode:next.id));
        }else{setState(()=>countdownSeconds--);}
      });
      return;
    }
    await stopCompleted(completionGen);
  }
  Future<void> stopCompleted(int completionGen)async{
    countdown?.cancel();
    if(!mounted||completionGen!=generation)return;
    setState((){countdownSeconds=0;opening=true;});
    try{
      await Future.wait([subtitles.stop(),audio.stop()]).timeout(const Duration(seconds:3));
      await player.stop().timeout(const Duration(seconds:5));
      final current=engine;
      if(current!=null&&current.connected)await current.request('/api/stop',body:{});
    }catch(_){
      final current=engine;engine=null;await current?.close();
    }finally{
      if(mounted&&completionGen==generation)setState(()=>opening=false);
    }
  }
  // A failed playback must release the torrent, not keep downloading behind the retry screen.
  Future<void> fail(int gen,String reason,{Object? cause})async{
    if(!mounted||gen!=generation)return;
    final failureGen=++generation;
    externalSubtitles.reset();
    poll?.cancel();
    final subtitleStop=Future.wait([subtitles.stop(),audio.stop()]);
    final wasReady=ready;
    if(wasReady){lastSaved=player.state.position.inSeconds;recoveryDeadline=DateTime.now().add(PlaybackCore.recoveryWindow);}
    final fault=cause==null?null:classifyPlaybackError(cause);
    if(fault==PlaybackFault.transient)playbackCore.record(sources,source,successful:false);
    final next=!qualitySwitching&&fault!=null&&withinRecoveryDeadline?playbackCore.next(rows:sources,current:source,
      fault:fault,quality:requestedQuality,manualSource:explicitSource):null;
    if(fault==PlaybackFault.rejectedCandidate){
      debugPrint('IsmePlayback: identity-recovery rejectedIndex=$source nextIndex=${next??-1} candidates=${playbackCore.rank(sources,quality:requestedQuality).length} attempts=${recovery.total}');
    }
    var cleaned=false;
    setState((){ready=false;activePlaybackSource=null;opening=true;status=next==null?'error':'recovering';
      message=next==null?reason:'Recovering playback…';});
    if(wasReady)await saveResume();
    if(!mounted||failureGen!=generation)return;
    final current=engine;
    try{
      await subtitleStop.timeout(const Duration(seconds:3));
      await player.stop().timeout(const Duration(seconds:5));
      if(current!=null&&current.connected)await current.request('/api/stop',body:{});
      else if(current!=null){engine=null;await current.close();}
      cleaned=true;
    }catch(_){
      if(identical(engine,current))engine=null;
      await current?.close();
    }finally{
      if(mounted&&failureGen==generation)setState(()=>opening=false);
    }
    if(!mounted||failureGen!=generation)return;
    if(next!=null&&cleaned&&withinRecoveryDeadline){
      await begin(next,resetBudget:false);
    }else if(next!=null){
      setState((){status='error';message=reason;});
    }
  }
  Future<void> begin(int index,{String? episode,bool resetBudget=true,bool manual=false})async{
    if(opening)return;
    if(resetBudget){recovery.reset();explicitSource=manual;recoveryDeadline=DateTime.now().add(PlaybackCore.recoveryWindow);}
    playbackCore.progress.reset(Duration.zero);
    recovery.record(index);
    final gen=++generation;
    externalSubtitles.reset();
    poll?.cancel();countdown?.cancel();
    final subtitleStop=Future.wait([subtitles.stop(),audio.stop()]);
    final wasReady=ready;
    if(wasReady){lastSaved=player.state.position.inSeconds;wantsPlayback=player.state.playing;}
    else if(status=='completed')wantsPlayback=true;
    final saved=wasReady?saveResume():historyWrites;
    setState((){source=index;activePlaybackSource=null;ready=false;opening=true;status='resolving';
      preparedEpisode='';
      if(episode!=null&&episode!=activeEpisode){activeEpisode=episode;sources=[];requestedQuality=null;lastSaved=0;wantsPlayback=true;introSkipped=false;showSkipIntro=false;}
      message=resetBudget?'Finding a compatible source':'Recovering playback…';peers=0;percent=0;countdownSeconds=0;latestMetrics={};nativeReadyMs=null;decoderOpenMs=null;playRequestMs=null;});
    try{
      await saved;
      await subtitleStop.timeout(const Duration(seconds:3));
      if(!mounted||gen!=generation)return;
      await player.stop().timeout(const Duration(seconds:8));
      if(!mounted||gen!=generation)return;
      if(engine!=null&&!engine!.connected){
        final old=engine;engine=null;await old?.close();
      }
      if(!mounted||gen!=generation)return;
      if(engine==null){
        final current=DesktopNativeEngine();engine=current;
        await current.connect();
      }
      if(!mounted||gen!=generation)return;
      final current=engine!;
      final episodeDate=episodes.where((e)=>e.id==activeEpisode).firstOrNull?.airDate??'';
      if(widget.movie.comingSoonAt(DateTime.now())||
          !airDateHasPassed(episodeDate,DateTime.now()))throw StateError('Media has not been released');
      final key=sourceKey(sources,index);
      if(playbackCore.identityRejected(sources,index))throw const PlaybackFailure(PlaybackFault.internal,'Movie file identity unverified');
      if((sources.isNotEmpty||index!=0)&&key==null)throw StateError('Playback source selection unavailable');
      final startedSession=await current.request('/api/start',body:{'id':widget.movie.id,'title':widget.movie.title,'year':widget.movie.year,'releaseDate':activeEpisode.isEmpty?widget.movie.releaseDate:episodeDate,
        'source':index,'episode':activeEpisode,
        if(key!=null)'offlineKey':key});
      if(!mounted||gen!=generation)return;
      final nativeGeneration=startedSession['generation'];
      if(nativeGeneration is! int)throw StateError('Missing playback generation');
      final started=Stopwatch()..start();
      // One request at a time; no overlapping Timer callbacks during source changes.
      while(mounted&&gen==generation){
        final state=await current.request('/api/state');
        if(!mounted||gen!=generation)return;
        if(!MediaIdentity.sessionFor(state,widget.movie.id,nativeGeneration)){
          await fail(gen,'Playback session mismatch. Retry this title.');
          return;
        }
        if(state['sources'] is List&&(state['sources'] as List).isNotEmpty&&
            !MediaIdentity.resolvedFor(state,widget.movie.id,expectedEpisode:activeEpisode)){
          await fail(gen,'Playback candidate identity mismatch. Retry this title.');
          return;
        }
        final phase=state['status']?.toString()??'loading';
        setState((){
          latestMetrics=state;
          status=phase;message=resetBudget?(state['message']?.toString()??'Preparing playback'):'Recovering playback…';
          if(state['sources'] is List&&(state['sources'] as List).isNotEmpty)sources=state['sources'] as List;
          peers=(state['peers'] as num?)?.toInt()??0;
          percent=((state['progress'] as num?)?.toInt()??0).clamp(0,100).toInt();
        });
        if(phase=='error'||phase=='idle'){
          final rejected=phase=='error'&&activeEpisode.isEmpty
              ?playbackCore.rejectMetadataCandidate(state,mediaId:widget.movie.id,
                generation:nativeGeneration,index:index,requestedKey:key,manualMagnet:false):null;
          await fail(gen,rejected==null?'Source stopped. Retry or choose another.':runtimeFailureMessage(rejected)!,
            cause:rejected??(phase=='error'?state['error']?.toString():null));
          return;
        }
        if(started.elapsed>const Duration(minutes:2)||!withinRecoveryDeadline){
          await fail(gen,'This source did not provide data in time. Retry or choose another.',
            cause:const PlaybackFailure(PlaybackFault.transient,'Media readiness deadline exceeded'));
          return;
        }
        if(phase=='ready'&&state['streamUrl'] is String){
          if(!MediaIdentity.readyFor(state,widget.movie.id,expectedEpisode:activeEpisode)){
            await fail(gen,'Playback identity mismatch. Retry this title.');return;
          }
          nativeReadyMs=started.elapsedMilliseconds;
          final decoderClock=Stopwatch()..start();
          final uri=current.streamUri(state['streamUrl'] as String);
          await player.open(Media(uri.toString(),httpHeaders:current.headers),play:false)
            .timeout(PlaybackCore.decoderOpenTimeout);
          if(!mounted||gen!=generation)return;
          decoderOpenMs=decoderClock.elapsedMilliseconds;
          assert((){
            final mode=widget.movie.episodic?'episode':'movie';
            debugPrint('IsmePlayback: identity-audit mode=$mode session=matched requestIdentity=matched runtimeAvailable=${MediaIdentity.catalogRuntime(widget.movie.runtime)!=null} labelChecks=${mode=='movie'?'passed':'not-movie'}');
            return true;
          }());
          if(!widget.movie.episodic){
            final expected=MediaIdentity.catalogRuntime(widget.movie.runtime);
            var actual=player.state.duration;
            // Some demuxers publish duration just after open. Wait only when
            // expected duration exists and the decoder has not reported one.
            if(expected!=null&&actual<=Duration.zero){
              // Bound the entire wait and cancel its subscription on exit.
              final duration=Completer<Duration>();
              final subscription=player.stream.duration.listen((d){
                if(d>Duration.zero&&!duration.isCompleted)duration.complete(d);
              });
              try{
                actual=player.state.duration;
                if(actual<=Duration.zero)actual=await duration.future.timeout(const Duration(seconds:3));
              }catch(_){actual=player.state.duration;}
              finally{await subscription.cancel();}
              if(!mounted||gen!=generation)return;
            }
            final rejection=MediaIdentity.runtimeRejection(expected,actual);
            debugPrint('IsmePlayback: runtime-check expectedMs=${expected?.inMilliseconds??-1} actualMs=${actual.inMilliseconds} result=${rejection??(expected==null||actual<=Duration.zero?'unverified':'match')}');
            if(rejection!=null){
              if(rejection=='Movie runtime mismatch'){
                final rejected=state['selectedSource'];
                if(rejected is int&&rejected==source&&playbackCore.rejectIdentity(sources,rejected)){
                  throw PlaybackFailure(PlaybackFault.rejectedCandidate,rejection);
                }
              }
              throw PlaybackFailure(PlaybackFault.internal,rejection);
            }
          }
          audio.start(AppPreferences.audio(widget.prefs));
          final language=DesktopPlaybackPreferences.language(widget.prefs);
          subtitles.start(language:language);
          final resume=library.getInt(resumeKey)??0;
          if(resume>0)await player.seek(Duration(seconds:resume)).timeout(const Duration(seconds:15));
          if(!mounted||gen!=generation)return;
          lastSaved=resume;
          final playClock=Stopwatch()..start();
          if(wantsPlayback)await player.play().timeout(const Duration(seconds:10));
          playRequestMs=playClock.elapsedMilliseconds;
          if(!mounted||gen!=generation)return;
          setState((){activePlaybackSource=ActivePlaybackSource.fromState(state);
            source=activePlaybackSource?.index??index;ready=true;opening=false;recoveryDeadline=null;});
          playbackCore.progress.reset(player.state.position);
          externalSubtitles.start(ExternalSubtitleService.mediaId(widget.movie.id,activeEpisode),preference:language);
          monitor(gen,current,nativeGeneration);
          unawaited(prepareNext(gen,current));
          if(player.state.completed)unawaited(completePlayback(gen));
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds:500));
      }
    }catch(error){
      if(mounted&&gen==generation)await fail(gen,
        runtimeFailureMessage(error)??'Could not start playback. Check the native engine or try another source.',
        cause:engine?.connected==true?error:null);
    }finally{
      if(mounted&&gen==generation)setState(()=>opening=false);
    }
  }
  void monitor(int gen,DesktopNativeEngine current,int nativeGeneration){
    poll=Timer.periodic(const Duration(seconds:2),(_)async{
      if(polling||!mounted||gen!=generation||!ready)return;
      polling=true;
      try{
        final state=await current.request('/api/state');
        if(!mounted||gen!=generation)return;
        if(!MediaIdentity.sessionFor(state,widget.movie.id,nativeGeneration)){
          await fail(gen,'Playback session mismatch.');
          return;
        }
        if(state['status']!='ready'){
          await fail(gen,'The media session stopped.',cause:state['status']=='error'?state['error']?.toString():null);
        }else if(ready){
          latestMetrics=state;
          final playing=player.state.playing&&!player.state.completed;
          if(!playing)playbackCore.progress.observe(player.state.position,playing:false);
          if(playing&&playbackCore.progress.stalledFor()>PlaybackCore.stallTimeout){
            await fail(gen,'Playback stalled. Trying another source.',cause:const PlaybackFailure(PlaybackFault.transient,'Playback stalled'));
            return;
          }
          unawaited(prepareNext(gen,current));
        }
      }catch(_){
        if(mounted&&gen==generation)await fail(gen,'Connection to the native engine was lost.');
      }finally{polling=false;}
    });
  }
  @override void dispose(){
    generation++;poll?.cancel();countdown?.cancel();
    externalSubtitles.dispose();
    if(ready){lastSaved=player.state.position.inSeconds;unawaited(saveResume());}
    unawaited(progress?.cancel());unawaited(errors?.cancel());unawaited(completion?.cancel());
    final current=engine;engine=null;
    // Stop the sidecar even if media_kit takes too long to dispose.
    unawaited(()async{
      try{await Future.wait([subtitles.dispose(),audio.dispose()]).timeout(const Duration(seconds:3));}catch(_){}
      try{await player.dispose().timeout(const Duration(seconds:8));}
      catch(_){}
      finally{await current?.close();}
    }());
    super.dispose();
  }
  Future<void> showDiagnostics()async{
    final data=latestMetrics;
    final metrics=data['timing'];
    final details=<String,String>{
      'Playback status':status,
      'Decoder':'media_kit / libmpv',
      'Transport':'Authenticated local HTTP',
      'Peers':(data['peers']??peers).toString(),
      'Position':'${player.state.position.inSeconds}s',
      'Duration':'${player.state.duration.inSeconds}s',
      if(data['downloadSpeed'] is num)'Download speed':'${((data['downloadSpeed'] as num)/1024).toStringAsFixed(1)} KiB/s',
      if(nativeReadyMs!=null)'Native ready (poll)':'$nativeReadyMs ms',
       if(decoderOpenMs!=null)'Decoder open':'$decoderOpenMs ms',
       if(playRequestMs!=null)'Play request':'$playRequestMs ms',
       if(metrics is Map)for(final key in ['resolvedMs','candidateResolvedMs','retirementWaitMs','metadataMs','readyMs'])
        if(metrics[key] is num&&metrics[key]>=0)key:'${metrics[key]} ms',
    };
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Playback diagnostics'),
      content:SizedBox(width:420,child:SingleChildScrollView(child:Column(
        mainAxisSize:MainAxisSize.min,children:[for(final item in details.entries)
          ListTile(dense:true,contentPadding:EdgeInsets.zero,title:Text(item.key),trailing:Text(item.value))]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))]));
  }
  IsmePlaybackPose get pose=>switch(status){
    'resolving'=>IsmePlaybackPose.finding,
    'loading'=>IsmePlaybackPose.connecting,
    'buffering'=>IsmePlaybackPose.buffering,
    'error'=>IsmePlaybackPose.failed,
    _=>IsmePlaybackPose.starting,
  };
  Future<void> chooseQuality()async{
    if(opening||settingsOpen)return;
    final gen=generation;
    settingsOpen=true;
    QualityChoice? choice;
    try{choice=await showPlayerPanel<QualityChoice>(context,title:'Quality',child:PlayerQualityMenu(
      rows:playbackCore.rank(sources),current:activePlaybackSource?.index??source,requested:requestedQuality,exact:explicitSource,
      details:activePlaybackSource?.details(player.state.width,player.state.height)??''));}
    finally{settingsOpen=false;}
    if(!mounted||gen!=generation||choice==null)return;
    final selected=choice.indexIn(sources);
    if(selected==null||playbackCore.identityRejected(sources,selected)){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('The selected source is no longer available.')));
      return;
    }
    if(qualitySwitching)return;
    final previousQuality=requestedQuality,previousExact=explicitSource;
    final previousIndex=activePlaybackSource?.index;
    final previousKey=previousIndex==null?null:sourceKey(sources,previousIndex);
    final changed=requestedQuality!=choice.quality||explicitSource!=choice.exact;
    requestedQuality=choice.quality;
    if(!changed&&ready&&selected==previousIndex)return;
    qualitySwitching=true;
    try{
      await begin(selected,manual:choice.exact);
      if(!mounted||generation!=gen+2||ready||previousKey==null)return;
      final previous=QualityChoice(null,0,key:previousKey).indexIn(sources);
      if(previous==null)return;
      requestedQuality=previousQuality;
      await begin(previous,manual:previousExact);
      if(mounted&&generation==gen+3&&ready){
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Quality switch failed. Previous source restored.')));
      }
    }finally{qualitySwitching=false;}
  }
  Future<void> switchBadSource()async{
    if(opening||qualitySwitching||sources.isEmpty)return;
    final current=activePlaybackSource?.index??source;
    final currentKey=sourceKey(sources,current);
    SourceReports.reportInBackground(
      stateImdbId:latestMetrics['imdbId'],mediaId:widget.movie.id,downloadKey:currentKey);
    final next=playbackCore.switchBadSource(rows:sources,current:current,quality:requestedQuality);
    if(next==null){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('No other sources available for this title.')));
      return;
    }
    final nextRow=qualityCandidates(sources,null).where((r)=>r['index']==next).firstOrNull;
    if(requestedQuality!=null&&nextRow!=null&&sourceQuality(nextRow)!=requestedQuality){
      requestedQuality=null;
    }
    if(ready){
      final pos=player.state.position.inSeconds;
      if(pos>0)lastSaved=pos;
    }
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Switching to next source…')));
    qualitySwitching=true;
    try{
      await begin(next,manual:false);
    }finally{qualitySwitching=false;}
  }
  Future<void> showSettings()async{
    if(opening||settingsOpen)return;
    final gen=generation;
    settingsOpen=true;
    String? action;
    try{action=await showPlayerPanel<String>(context,title:'Settings',child:Builder(builder:(ctx)=>Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(title:Text(displayTitle,maxLines:2,overflow:TextOverflow.ellipsis),
        subtitle:Text(activePlaybackSource?.details(player.state.width,player.state.height)??'',maxLines:3,overflow:TextOverflow.ellipsis)),
      const Divider(),
      ListTile(autofocus:true,leading:const Icon(Icons.signal_cellular_alt),title:const Text('Quality'),
        subtitle:Text(explicitSource?'Manual source':requestedQuality??'Automatic'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'quality')),
      if(sources.length>1)ListTile(leading:const Icon(Icons.swap_horiz),title:const Text('Bad quality or audio? Switch source'),
        subtitle:const Text('Skip this copy and try the next source'),onTap:()=>Navigator.pop(ctx,'switch_bad')),
      if(ready)...[
        ListTile(leading:const Icon(Icons.speed),title:const Text('Speed'),subtitle:Text('${player.state.rate}×'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'speed')),
        ListTile(leading:const Icon(Icons.audiotrack),title:const Text('Audio'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'audio')),
        ListTile(leading:const Icon(Icons.closed_caption_outlined),title:const Text('Subtitles'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'subtitles')),
        ListTile(leading:const Icon(Icons.aspect_ratio),title:const Text('Picture size'),subtitle:Text(fillPicture?'Fill screen':'Fit screen'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'picture')),
        ListTile(leading:const Icon(Icons.volume_up),title:const Text('Volume'),subtitle:Text('${player.state.volume.round()}%'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,'volume')),
      ],
    ])));}
    finally{settingsOpen=false;}
    if(!mounted||gen!=generation||action==null)return;
    if(action=='quality')await chooseQuality();
    if(action=='switch_bad')await switchBadSource();
    if(action=='subtitles')await DesktopSubtitleButton(player:player,session:externalSubtitles).show(context);
    if(action=='audio'){
      final menu=PlaybackTrackMenu(player:player,subtitles:false,automaticAudio:audio);
      final id=await showPlayerPanel<String>(context,title:'Audio',child:Builder(builder:(ctx)=>Column(mainAxisSize:MainAxisSize.min,children:[
        for(final track in player.state.tracks.audio)ListTile(
          title:Text(menu.label(track.id,track.title,track.language)),
          trailing:track.id==player.state.track.audio.id?const Icon(Icons.check):null,
          onTap:()=>Navigator.pop(ctx,track.id)),
      ])));
      if(mounted&&gen==generation&&id!=null)await menu.choose(context,id);
    }
    if(action=='picture'){
      final fill=await showPlayerPanel<bool>(context,title:'Picture size',child:Builder(builder:(ctx)=>Column(mainAxisSize:MainAxisSize.min,children:[
        for(final value in [false,true])ListTile(title:Text(value?'Fill screen':'Fit screen'),trailing:value==fillPicture?const Icon(Icons.check):null,onTap:()=>Navigator.pop(ctx,value)),
      ])));
      if(mounted&&gen==generation&&fill!=null)setState(()=>fillPicture=fill);
    }
    if(action=='speed'||action=='volume'){
      final speed=action=='speed';
      final value=await showPlayerPanel<double>(context,title:speed?'Speed':'Volume',child:Builder(builder:(ctx)=>Column(mainAxisSize:MainAxisSize.min,children:[
        for(final value in (speed?<double>[.5,.75,1,1.25,1.5,2]:<double>[0,25,50,75,100]))
          ListTile(title:Text(speed?'${value}×':'${value.round()}%'),trailing:value==(speed?player.state.rate:player.state.volume)?const Icon(Icons.check):null,
            onTap:()=>Navigator.pop(ctx,value)),
      ])));
      if(!mounted||gen!=generation||value==null)return;
      try{if(speed){await player.setRate(value);}else{await player.setVolume(value);}if(mounted)setState((){});}
      catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not apply this playback setting.')));}
    }
  }
  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:CinemaColors.black,
    appBar:AppBar(backgroundColor:CinemaColors.black,title:Text(displayTitle),
      actions:[IconButton(tooltip:'Playback diagnostics',onPressed:()=>unawaited(showDiagnostics()),icon:const Icon(Icons.info_outline)),if(ready)...[
        PlaybackTrackMenu(player:player,subtitles:false,automaticAudio:audio),DesktopSubtitleButton(player:player,session:externalSubtitles),
        if(sources.length>1)IconButton(tooltip:'Bad source? Switch to next',icon:const Icon(Icons.swap_horiz),
          onPressed:opening||qualitySwitching?null:()=>unawaited(switchBadSource())),
        if(nextEpisode!=null)IconButton(tooltip:'Next episode',icon:const Icon(Icons.skip_next),
          onPressed:opening?null:()=>unawaited(begin(0,episode:nextEpisode!.id))),
      ],if(sources.isNotEmpty||ready)IconButton(tooltip:'Player settings',
        onPressed:opening?null:()=>unawaited(showSettings()),icon:const Icon(Icons.settings))]),
    body:ready?Stack(fit:StackFit.expand,children:[
      Video(controller:video,fit:fillPicture?BoxFit.cover:BoxFit.contain,wakelock:DesktopPlaybackPreferences.awake(widget.prefs),
        subtitleViewConfiguration:DesktopPlaybackPreferences.subtitles(widget.prefs)),
      if(showSkipIntro)Positioned(right:24,bottom:72,child:FilledButton.tonalIcon(
        onPressed:(){
          final target=SkipIntroPolicy.targetPosition(player.state.position,player.state.duration);
          setState((){introSkipped=true;showSkipIntro=false;});
          unawaited(player.seek(target));
        },
        icon:const Icon(Icons.fast_forward_rounded,size:18),label:const Text('Skip Intro'))),
    ]):
      status!='error'&&status!='completed'?MinimalPlaybackLoading(
        caption:status=='ready'&&message!='Recovering playback…'?'Starting playback…':message,
        peerCaption:connectedPeerCaption(latestMetrics,unavailable:status=='recovering'||status=='resolving'),
        large:true):Center(child:SingleChildScrollView(child:Padding(
      padding:const EdgeInsets.all(32),child:Column(mainAxisSize:MainAxisSize.min,children:[
        PlaybackMascot(pose:pose,size:160),
        const SizedBox(height:20),
        Text(message,textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleLarge),
        if(status=='completed')...[
          const SizedBox(height:16),
          if(nextEpisode!=null)...[
            SizedBox(width:360,child:ClipRRect(borderRadius:BorderRadius.circular(12),
              child:AspectRatio(aspectRatio:16/9,child:CinemaArt(nextEpisode!.thumbnail.isNotEmpty?
                nextEpisode!.thumbnail:widget.movie.art,cacheWidth:640)))),
            const SizedBox(height:12),
            Text('Up next · S${nextEpisode!.season} E${nextEpisode!.number}',style:const TextStyle(color:CinemaColors.muted)),
            Text(nextEpisode!.title,textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:12),
            FilledButton(onPressed:opening?null:()=>unawaited(begin(0,episode:nextEpisode!.id)),
              child:Text(countdownSeconds>0?'Play next episode · ${countdownSeconds}s':'Play next episode')),
            if(countdownSeconds>0)TextButton(onPressed:()=>unawaited(stopCompleted(generation)),
              child:const Text('Cancel autoplay')),
          ],
          TextButton(onPressed:opening?null:()=>unawaited(begin(source,manual:explicitSource)),child:const Text('Replay')),
        ],
        if(status=='error')...[
          const SizedBox(height:16),
          FilledButton(onPressed:opening||playbackCore.identityRejected(sources,source)?null:()=>unawaited(begin(source,manual:explicitSource)),child:const Text('Retry')),
          if(sources.length>1)TextButton(onPressed:opening?null:()=>unawaited(chooseQuality()),child:const Text('Choose quality or source')),
        ],
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Back to library')),
      ])))));
}

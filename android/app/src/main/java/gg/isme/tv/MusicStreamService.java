package gg.isme.tv;

import android.app.*;
import android.content.*;
import android.media.*;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.net.Uri;
import android.os.*;
import org.json.*;
import java.net.*;
import java.io.*;
import java.util.*;

/** Native audio queue. The Flutter resolver supplies audio-only URLs for the same YouTube video ID. */
public final class MusicStreamService extends Service {
    private static final String CHANNEL="isme_stream_music";
    private static final int NOTIFICATION=5231;
    private static MusicStreamService instance;
    private final Handler main=new Handler(Looper.getMainLooper());
    interface Resolution { void success(String url); void failure(String code); }
    interface Resolver { void resolve(String id,Resolution result); }
    private static Resolver resolver;
    static void attach(Resolver value){resolver=value;}
    static void detach(){resolver=null;}
    private final ArrayList<String> originalOrder=new ArrayList<>();
    private final ArrayList<Track> tracks=new ArrayList<>();
    private MediaPlayer player;
    private MediaSession session;
    private AudioManager audio;
    private AudioFocusRequest focus;
    private PowerManager.WakeLock loadingLock;
    private boolean ready,playing,focused,wantPlay,repeat,shuffle,autoplay=true;
    private int index,generation;
    private String phase="stopped",source="Music queue",error="";
    private final BroadcastReceiver noisy=new BroadcastReceiver(){
        @Override public void onReceive(Context c,Intent i){pause();}
    };
    private static final class Track {
        final String id,label,artist;
        Track(JSONObject object)throws Exception{
            id=object.getString("id");
            if(!id.matches("[A-Za-z0-9_-]{11}"))throw new IOException("Invalid track");
            label=bounded(object.optString("label"),"Track");
            artist=bounded(object.optString("channel"),"YouTube");
        }
        Map<String,Object> data(){
            Map<String,Object> m=new HashMap<>();m.put("id",id);m.put("label",label);m.put("channel",artist);return m;
        }
    }
    private static String bounded(String s,String fallback){if(s==null||s.trim().isEmpty())return fallback;return s.substring(0,Math.min(120,s.length()));}
    static boolean validQueue(String raw){
        try{parseQueue(raw);return true;}catch(Exception e){return false;}
    }
    private static ArrayList<Track> parseQueue(String raw)throws Exception{
        if(raw==null||raw.length()>65536)throw new IOException("Queue too large");
        JSONObject data=new JSONObject(raw);JSONArray a=data.getJSONArray("queue");
        if(a.length()<1||a.length()>50)throw new IOException("Invalid queue");
        ArrayList<Track> result=new ArrayList<>();Set<String> ids=new HashSet<>();
        for(int i=0;i<a.length();i++){Track t=new Track(a.getJSONObject(i));if(!ids.add(t.id))throw new IOException("Duplicate track");result.add(t);}
        if(!ids.contains(data.getString("value")))throw new IOException("Missing selection");
        return result;
    }
    private Track track(){return tracks.isEmpty()?null:tracks.get(index);}
    static Map<String,Object> snapshot(){
        Map<String,Object> m=new HashMap<>();MusicStreamService s=instance;
        m.put("phase",s==null?"stopped":s.phase);
        if(s==null)return m;
        m.put("source",s.source);m.put("autoplay",s.autoplay);m.put("index",s.index);m.put("repeat",s.repeat);m.put("shuffle",s.shuffle);m.put("error",s.error);
        if(s.track()!=null)m.put("track",s.track().data());
        ArrayList<Map<String,Object>> queue=new ArrayList<>();
        for(Track t:s.tracks)queue.add(t.data());m.put("queue",queue);
        m.put("position",s.position());m.put("duration",s.duration());return m;
    }
    static void control(Context context,String action,int value,int other){
        if("stop".equals(action)){context.stopService(new Intent(context,MusicStreamService.class));return;}
        MusicStreamService s=instance;if(s==null)return;
        switch(action){
            case "play":s.play();break;
            case "pause":s.pause();break;
            case "toggle":if(s.playing||s.wantPlay)s.pause();else s.play();break;
            case "seek":s.seek(value);break;
            case "next":s.move(1);break;
            case "previous":s.move(-1);break;
            case "select":if(value>=0&&value<s.tracks.size())s.load(value,true);break;
            case "retry":if(s.track()!=null)s.load(s.index,true);break;
            case "repeat":s.repeat=!s.repeat;s.refresh();break;
            case "autoplay":s.autoplay=value!=0;s.refresh();break;
            case "shuffle":
                s.shuffle=!s.shuffle;
                if(s.shuffle)Collections.shuffle(s.tracks.subList(s.index+1,s.tracks.size()));
                else s.tracks.subList(s.index+1,s.tracks.size()).sort(Comparator.comparingInt(t->s.originalOrder.indexOf(t.id)));
                s.refresh();break;
            case "clear":s.tracks.subList(s.index+1,s.tracks.size()).clear();s.refresh();break;
            case "remove":if(value>s.index&&value<s.tracks.size()){s.tracks.remove(value);s.refresh();}break;
            case "reorder":if(value>s.index&&other>s.index&&value<s.tracks.size()&&other<s.tracks.size()){Track t=s.tracks.remove(value);s.tracks.add(other,t);s.refresh();}break;
        }
    }
    static boolean enqueueNext(String raw){
        MusicStreamService s=instance;
        if(s==null||s.track()==null||raw==null||raw.length()>2048)return false;
        try{
            Track t=new Track(new JSONObject(raw));
            int existing=-1;
            for(int i=0;i<s.tracks.size();i++)if(s.tracks.get(i).id.equals(t.id)){existing=i;break;}
            if(existing>=0&&existing<=s.index)return false;
            if(existing<0&&s.tracks.size()>=50)return false;
            if(existing>=0)s.tracks.remove(existing);
            s.tracks.add(s.index+1,t);
            s.originalOrder.remove(t.id);
            int current=s.originalOrder.indexOf(s.track().id);
            s.originalOrder.add(current<0?s.originalOrder.size():current+1,t.id);
            s.refresh();return true;
        }catch(Exception e){return false;}
    }
    static boolean active(){return instance!=null&&instance.track()!=null;}
    @Override public void onCreate(){
        super.onCreate();instance=this;
        getSystemService(NotificationManager.class).createNotificationChannel(new NotificationChannel(CHANNEL,"Music streaming",NotificationManager.IMPORTANCE_LOW));
        session=new MediaSession(this,"isme.gg Music");
        session.setCallback(new MediaSession.Callback(){
            @Override public void onPlay(){play();}
            @Override public void onPause(){pause();}
            @Override public void onStop(){stopSelf();}
            @Override public void onSkipToNext(){move(1);}
            @Override public void onSkipToPrevious(){move(-1);}
            @Override public void onSeekTo(long pos){seek(pos);}
        });session.setActive(true);
        audio=getSystemService(AudioManager.class);
        loadingLock=getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"isme.gg:music-prepare");
        loadingLock.setReferenceCounted(false);
        focus=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setWillPauseWhenDucked(true).setOnAudioFocusChangeListener(change->{if(change<0)pause();},main).build();
        IntentFilter filter=new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY);
        if(Build.VERSION.SDK_INT>=33)registerReceiver(noisy,filter,Context.RECEIVER_NOT_EXPORTED);else registerReceiver(noisy,filter);
    }
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        String action=intent==null?null:intent.getAction();
        if("queue".equals(action)){
            try{
                String raw=intent.getStringExtra("queue");ArrayList<Track> list=parseQueue(raw);JSONObject data=new JSONObject(raw);
                tracks.clear();tracks.addAll(list);originalOrder.clear();for(Track t:tracks)originalOrder.add(t.id);index=0;
                for(int i=0;i<tracks.size();i++)if(tracks.get(i).id.equals(data.getString("value"))){index=i;break;}
                source=bounded(data.optString("source"),"Music queue");autoplay=data.optBoolean("autoplay",true);repeat=false;shuffle=false;
                phase="loading";startForeground(NOTIFICATION,notification());load(index,true);
            }catch(Exception e){stopSelf();}
        }else if("toggle".equals(action)){if(playing||wantPlay)pause();else play();}
        else if("next".equals(action))move(1);
        else if("previous".equals(action))move(-1);
        else if("stop".equals(action))stopSelf();
        else stopSelf();
        return START_NOT_STICKY;
    }
    private static boolean validAudioUrl(String value){
        try{
            URI u=new URI(value);String host=u.getHost();
            return "https".equals(u.getScheme())&&host!=null&&(host.equals("googlevideo.com")||host.endsWith(".googlevideo.com"))&&u.getUserInfo()==null&&u.getPort()==-1&&u.getFragment()==null&&value.length()<=16384;
        }catch(Exception e){return false;}
    }
    private void load(int next,boolean auto){
        if(next<0||next>=tracks.size())return;
        releasePlayer();index=next;wantPlay=auto;phase="loading";error="";final int token=++generation;final Track t=track();refresh();
        android.util.Log.i("IsmeMusic", "track="+t.id+" stage=native_resolution_start");
        if(loadingLock!=null)loadingLock.acquire(50000L);
        final Resolver r=resolver;
        if(r==null){fail("Audio resolver is unavailable. Reopen Music.");return;}
        try{
            r.resolve(t.id,new Resolution(){
                @Override public void success(String url){main.post(()->{
                    if(instance!=MusicStreamService.this||token!=generation)return;
                    if(!validAudioUrl(url)){fail("No supported audio stream for this track.");return;}
                    android.util.Log.i("IsmeMusic", "track="+t.id+" stage=native_open host=googlevideo.com");
                    prepare(url,token);
                });}
                @Override public void failure(String code){main.post(()->{
                    if(instance!=MusicStreamService.this||token!=generation)return;
                    android.util.Log.i("IsmeMusic", "track="+t.id+" stage=native_resolution result="+(code!=null&&code.matches("AUDIO_[A-Z_]{1,40}")?code:"UNKNOWN"));
                    if("AUDIO_ACCESS_DENIED".equals(code))fail("YouTube refused audio access (403). Choose another track.");
                    else if("AUDIO_RESTRICTED".equals(code))fail("This track requires authorized access.");
                    else if("AUDIO_TIMEOUT".equals(code))fail("Audio source timed out. Retry.");
                    else if("AUDIO_UNAVAILABLE".equals(code))fail("No playable audio is available for this track.");
                    else fail("Could not resolve the audio source. Retry.");
                });}
            });
        }catch(RuntimeException e){fail("Audio resolution failed.");}
        main.postDelayed(()->{if(instance==this&&token==generation&&"loading".equals(phase)){generation++;fail("Audio connection timed out.");}},45000);
    }
    private void prepare(String url,int token){
        try{
            MediaPlayer p=new MediaPlayer();player=p;
            p.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build());
            p.setWakeMode(this,PowerManager.PARTIAL_WAKE_LOCK);
            p.setOnPreparedListener(prepared->{
                if(player!=prepared||token!=generation)return;
                try{
                    boolean hasAudio=false;
                    for(MediaPlayer.TrackInfo info:prepared.getTrackInfo()){
                        if(info.getTrackType()==MediaPlayer.TrackInfo.MEDIA_TRACK_TYPE_VIDEO){fail("Video streams are not accepted.");return;}
                        if(info.getTrackType()==MediaPlayer.TrackInfo.MEDIA_TRACK_TYPE_AUDIO)hasAudio=true;
                    }
                    if(!hasAudio){fail("No audio track available.");return;}
                }catch(RuntimeException e){fail("Audio unavailable.");return;}
                ready=true;phase="paused";android.util.Log.i("IsmeMusic", "track="+track().id+" stage=native_prepared duration_ms="+duration());if(wantPlay)play();else refresh();releaseLoadingLock();
            });
            p.setOnCompletionListener(completed->{if(player==completed){
                playing=false;wantPlay=false;
                if(repeat){phase="ended";play();}
                else if(autoplay&&index+1<tracks.size())load(index+1,true);
                else{phase="ended";releaseFocus();refresh();}
            }});
            p.setOnErrorListener((failed,what,extra)->{if(player==failed){android.util.Log.i("IsmeMusic","track="+track().id+" stage=native_error what="+what+" extra="+extra);fail("Audio stream failed. Retry or choose another track.");}return true;});
            // Use the native URI/HTTP transport; never create a video surface.
            p.setDataSource(url);p.prepareAsync();
        }catch(Exception e){fail("Audio could not prepare.");}
    }
    private void move(int delta){int next=index+delta;if(next>=0&&next<tracks.size())load(next,true);}
    private int position(){try{return ready&&player!=null?player.getCurrentPosition():0;}catch(RuntimeException e){return 0;}}
    private int duration(){try{return ready&&player!=null?Math.max(0,player.getDuration()):0;}catch(RuntimeException e){return 0;}}
    private void play(){
        wantPlay=true;
        if(!ready||player==null){if("error".equals(phase)&&track()!=null)load(index,true);return;}
        if(!focused)focused=audio.requestAudioFocus(focus)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
        if(!focused){wantPlay=false;phase="paused";refresh();return;}
        try{if("ended".equals(phase))player.seekTo(0);player.start();playing=true;phase="playing";refresh();}catch(RuntimeException e){fail("Audio playback failed.");}
    }
    private void pause(){
        wantPlay=false;
        if(ready&&player!=null&&playing){try{player.pause();}catch(RuntimeException e){fail("Audio pause failed.");return;}playing=false;phase="paused";}
        releaseFocus();refresh();
    }
    private void seek(long at){if(ready&&player!=null)try{player.seekTo((int)Math.max(0,Math.min(at,duration())));refresh();}catch(RuntimeException e){fail("Seek failed.");}}
    private void releaseFocus(){if(focused){audio.abandonAudioFocusRequest(focus);focused=false;}}
    private void releaseLoadingLock(){if(loadingLock!=null&&loadingLock.isHeld())loadingLock.release();}
    private void releasePlayer(){releaseLoadingLock();ready=false;playing=false;wantPlay=false;releaseFocus();MediaPlayer old=player;player=null;if(old!=null)old.release();}
    private void fail(String message){generation++;releasePlayer();phase="error";error=message;refresh();}
    private PendingIntent action(String name,int code){return PendingIntent.getService(this,code,new Intent(this,MusicStreamService.class).setAction(name),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);}
    private Notification notification(){
        Track t=track();PendingIntent open=PendingIntent.getActivity(this,5232,new Intent(this,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP|Intent.FLAG_ACTIVITY_CLEAR_TOP),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        return new Notification.Builder(this,CHANNEL).setSmallIcon(android.R.drawable.ic_media_play).setContentTitle(t==null?"isme.gg Music":t.label)
            .setContentText(t==null?"Audio":t.artist+" · isme.gg Music").setContentIntent(open).setOnlyAlertOnce(true).setVisibility(Notification.VISIBILITY_PUBLIC).setOngoing(playing)
            .addAction(new Notification.Action.Builder(android.R.drawable.ic_media_previous,"Previous",action("previous",5233)).build())
            .addAction(new Notification.Action.Builder(playing?android.R.drawable.ic_media_pause:android.R.drawable.ic_media_play,playing?"Pause":"Play",action("toggle",5234)).build())
            .addAction(new Notification.Action.Builder(android.R.drawable.ic_media_next,"Next",action("next",5235)).build())
            .addAction(new Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel,"Stop",action("stop",5236)).build())
            .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken()).setShowActionsInCompactView(0,1,2)).build();
    }
    private void refresh(){
        if(session==null)return;
        Track t=track();if(t==null)return;
        session.setMetadata(new MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE,t.label).putString(MediaMetadata.METADATA_KEY_ARTIST,t.artist).putLong(MediaMetadata.METADATA_KEY_DURATION,duration()).build());
        int state=playing?PlaybackState.STATE_PLAYING:"loading".equals(phase)?PlaybackState.STATE_BUFFERING:"error".equals(phase)?PlaybackState.STATE_ERROR:PlaybackState.STATE_PAUSED;
        session.setPlaybackState(new PlaybackState.Builder().setActions(PlaybackState.ACTION_PLAY|PlaybackState.ACTION_PAUSE|PlaybackState.ACTION_PLAY_PAUSE|PlaybackState.ACTION_STOP|PlaybackState.ACTION_SEEK_TO|PlaybackState.ACTION_SKIP_TO_NEXT|PlaybackState.ACTION_SKIP_TO_PREVIOUS).setState(state,position(),playing?1:0).build());
        getSystemService(NotificationManager.class).notify(NOTIFICATION,notification());
    }
    @Override public void onTaskRemoved(Intent root){stopSelf();}
    @Override public void onDestroy(){
        generation++;if(instance==this)instance=null;main.removeCallbacksAndMessages(null);
        try{unregisterReceiver(noisy);}catch(IllegalArgumentException ignored){}
        releasePlayer();if(session!=null){session.setActive(false);session.release();session=null;}stopForeground(STOP_FOREGROUND_REMOVE);super.onDestroy();
    }
    @Override public IBinder onBind(Intent intent){return null;}
}

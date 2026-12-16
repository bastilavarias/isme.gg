package gg.isme.tv;

import android.app.*;
import android.content.*;
import android.media.*;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.net.Uri;
import android.os.*;
import android.util.Base64;
import org.json.*;
import java.net.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.*;

/** Owns the queue independently of Flutter/WebView. Only licensed Archive MP3s. */
public final class MusicStreamService extends Service {
    private static final String CHANNEL="isme_stream_music";
    private static final int NOTIFICATION=5231;
    private static MusicStreamService instance;
    private final Handler main=new Handler(Looper.getMainLooper());
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final ArrayList<Track> tracks=new ArrayList<>();
    private MediaPlayer player;
    private MediaSession session;
    private AudioManager audio;
    private AudioFocusRequest focus;
    private boolean ready,playing,focused,wantPlay,repeat,shuffle,autoplay=true;
    private int index,generation;
    private String phase="stopped",source="Music queue",error="";
    private final BroadcastReceiver noisy=new BroadcastReceiver(){
        @Override public void onReceive(Context c,Intent i){pause();}
    };
    private static final class Track {
        final String id,item,file,label,artist,license;
        Track(JSONObject object)throws Exception{
            id=object.getString("id");
            if(id.length()>512||!id.matches("ia:[A-Za-z0-9_-][A-Za-z0-9_.-]{0,99}:[A-Za-z0-9_-]{1,400}"))throw new IOException("Invalid track");
            String[] parts=id.split(":",3);item=parts[1];
            byte[] bytes=Base64.decode(parts[2],Base64.URL_SAFE|Base64.NO_PADDING|Base64.NO_WRAP);
            file=new String(bytes,StandardCharsets.UTF_8);
            if(file.length()>200||!file.toLowerCase(Locale.ROOT).endsWith(".mp3")||file.contains("/")||file.contains("\\")||file.chars().anyMatch(c->c<32||c==127))throw new IOException("Invalid file");
            label=bounded(object.optString("label"),"Track");
            artist=bounded(object.optString("channel"),"Netlabel artist");
            license=object.optString("license");
        }
        Map<String,Object> data(){
            Map<String,Object> m=new HashMap<>();m.put("id",id);m.put("label",label);m.put("channel",artist);m.put("license",license);return m;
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
        m.put("source",s.source);m.put("index",s.index);m.put("repeat",s.repeat);m.put("shuffle",s.shuffle);m.put("error",s.error);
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
            case "shuffle":s.shuffle=!s.shuffle;if(s.shuffle)Collections.shuffle(s.tracks.subList(s.index+1,s.tracks.size()));s.refresh();break;
            case "remove":if(value>s.index&&value<s.tracks.size()){s.tracks.remove(value);s.refresh();}break;
            case "reorder":if(value>s.index&&other>s.index&&value<s.tracks.size()&&other<s.tracks.size()){Track t=s.tracks.remove(value);s.tracks.add(other,t);s.refresh();}break;
        }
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
                tracks.clear();tracks.addAll(list);index=0;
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
    private static boolean license(String value){
        try{
            URI u=new URI(value);
            return ("http".equals(u.getScheme())||"https".equals(u.getScheme()))&&"creativecommons.org".equals(u.getHost())&&u.getPort()==-1&&u.getUserInfo()==null&&u.getQuery()==null&&u.getFragment()==null
                &&u.getPath().matches("/(?:licenses/(?:by|by-sa|by-nd|by-nc|by-nc-sa|by-nc-nd)/(?:1\\.0|2\\.0|2\\.5|3\\.0|4\\.0)(?:/[a-z-]{2,12})?|publicdomain/zero/1\\.0)/?");
        }catch(Exception e){return false;}
    }
    private static String resolve(Track t)throws Exception{
        URL url=new URL("https://archive.org/metadata/"+t.item);
        HttpURLConnection c=(HttpURLConnection)url.openConnection();c.setInstanceFollowRedirects(false);c.setConnectTimeout(12000);c.setReadTimeout(12000);
        try{
            if(c.getResponseCode()!=200)throw new IOException("Metadata unavailable");
            ByteArrayOutputStream out=new ByteArrayOutputStream();
            try(InputStream in=c.getInputStream()){
                byte[] b=new byte[8192];int n;
                while((n=in.read(b))!=-1){if(out.size()+n>4*1024*1024)throw new IOException("Metadata too large");out.write(b,0,n);}
            }
            JSONObject root=new JSONObject(out.toString("UTF-8")),metadata=root.getJSONObject("metadata");
            if(!"audio".equals(metadata.optString("mediatype"))||!license(metadata.optString("licenseurl"))||metadata.optBoolean("access-restricted-item")||metadata.optBoolean("private"))throw new IOException("Track unavailable");
            JSONArray files=root.getJSONArray("files");
            for(int i=0;i<files.length();i++){
                JSONObject f=files.getJSONObject(i);String format=f.optString("format");
                if(t.file.equals(f.optString("name"))&&("MP3".equals(format)||"VBR MP3".equals(format))&&!f.optBoolean("private")&&(!f.has("licenseurl")||license(f.optString("licenseurl")))){
                    return new Uri.Builder().scheme("https").authority("archive.org").appendPath("download").appendPath(t.item).appendPath(t.file).build().toString();
                }
            }
            throw new IOException("Audio file no longer available");
        }finally{c.disconnect();}
    }
    private void load(int next,boolean auto){
        if(next<0||next>=tracks.size())return;
        releasePlayer();index=next;wantPlay=auto;phase="loading";error="";final int token=++generation;final Track t=track();refresh();
        worker.execute(()->{
            MediaPlayer candidate=null;
            try{
                String url=resolve(t);
                candidate=new MediaPlayer();
                candidate.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build());
                candidate.setWakeMode(this,PowerManager.PARTIAL_WAKE_LOCK);
                candidate.setDataSource(url);
                final MediaPlayer p=candidate;
                main.post(()->{
                    if(instance!=this||token!=generation){p.release();return;}
                    player=p;
                    p.setOnPreparedListener(prepared->{
                        if(player!=prepared)return;
                        try{for(MediaPlayer.TrackInfo info:prepared.getTrackInfo())if(info.getTrackType()==MediaPlayer.TrackInfo.MEDIA_TRACK_TYPE_VIDEO){fail("Not an audio-only file.");return;}}catch(RuntimeException e){fail("Audio unavailable.");return;}
                        ready=true;phase="paused";if(wantPlay)play();else refresh();
                    });
                    p.setOnCompletionListener(completed->{if(player==completed){
                        playing=false;wantPlay=false;
                        if(repeat){seek(0);play();}
                        else if(autoplay&&index+1<tracks.size())load(index+1,true);
                        else{phase="ended";releaseFocus();refresh();}
                    }});
                    p.setOnErrorListener((failed,what,extra)->{if(player==failed)fail("Audio stream failed. Retry or choose another track.");return true;});
                    try{p.prepareAsync();}catch(RuntimeException e){fail("Audio could not prepare.");}
                });
            }catch(Exception e){if(candidate!=null)candidate.release();main.post(()->{if(instance==this&&token==generation)fail("Audio unavailable or license no longer supported.");});}
        });
        main.postDelayed(()->{if(instance==this&&token==generation&&"loading".equals(phase)){generation++;fail("Audio connection timed out.");}},40000);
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
    private void releasePlayer(){ready=false;playing=false;wantPlay=false;releaseFocus();MediaPlayer old=player;player=null;if(old!=null)old.release();}
    private void fail(String message){releasePlayer();phase="error";error=message;refresh();}
    private PendingIntent action(String name,int code){return PendingIntent.getService(this,code,new Intent(this,MusicStreamService.class).setAction(name),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);}
    private Notification notification(){
        Track t=track();PendingIntent open=PendingIntent.getActivity(this,5232,new Intent(this,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP|Intent.FLAG_ACTIVITY_CLEAR_TOP),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        return new Notification.Builder(this,CHANNEL).setSmallIcon(android.R.drawable.ic_media_play).setContentTitle(t==null?"isme.gg Music":t.label)
            .setContentText(t==null?"Audio":t.artist+" · Internet Archive").setContentIntent(open).setOnlyAlertOnce(true).setVisibility(Notification.VISIBILITY_PUBLIC).setOngoing(playing)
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
        generation++;if(instance==this)instance=null;main.removeCallbacksAndMessages(null);worker.shutdownNow();
        try{unregisterReceiver(noisy);}catch(IllegalArgumentException ignored){}
        releasePlayer();if(session!=null){session.setActive(false);session.release();session=null;}stopForeground(STOP_FOREGROUND_REMOVE);super.onDestroy();
    }
    @Override public IBinder onBind(Intent intent){return null;}
}

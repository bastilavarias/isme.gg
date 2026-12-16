package gg.isme.tv;

import android.app.*;
import android.content.*;
import android.media.*;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.net.Uri;
import android.os.*;
import java.util.HashMap;
import java.util.Map;

/** Independent player for audio documents selected by the user. No YouTube transport. */
public final class MusicAudioService extends Service {
    private static final String CHANNEL="isme_local_music";
    private static final int NOTIFICATION=5221;
    private static MusicAudioService instance;
    private MediaPlayer player;
    private MediaSession session;
    private AudioManager audio;
    private AudioFocusRequest focus;
    private boolean focused,ready,playing;
    private String title="Local audio",artist="",phase="loading";
    private final BroadcastReceiver noisy=new BroadcastReceiver(){
        @Override public void onReceive(Context context,Intent intent){pause();}
    };

    static Map<String,Object> snapshot(){
        Map<String,Object> state=new HashMap<>();
        MusicAudioService s=instance;
        state.put("phase",s==null?"stopped":s.phase);
        if(s!=null){
            state.put("title",s.title);state.put("artist",s.artist);
            int at=0,length=0;
            if(s.ready&&s.player!=null){try{at=s.player.getCurrentPosition();length=s.player.getDuration();}catch(RuntimeException ignored){}}
            state.put("position",at);state.put("duration",length);
        }
        return state;
    }
    static void control(Context context,String action,long at){
        if("stop".equals(action)){context.stopService(new Intent(context,MusicAudioService.class));return;}
        MusicAudioService s=instance;
        if(s==null)return;
        switch(action){
            case "play":s.play();break;
            case "pause":s.pause();break;
            case "seek":s.seek(at);break;
        }
    }
    @Override public void onCreate(){
        super.onCreate();instance=this;
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel(CHANNEL,"Music audio",NotificationManager.IMPORTANCE_LOW));
        session=new MediaSession(this,"isme.gg Music");
        session.setCallback(new MediaSession.Callback(){
            @Override public void onPlay(){play();}
            @Override public void onPause(){pause();}
            @Override public void onStop(){stopSelf();}
            @Override public void onSeekTo(long pos){seek(pos);}
        });
        session.setActive(true);
        audio=getSystemService(AudioManager.class);
        focus=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setWillPauseWhenDucked(true).setOnAudioFocusChangeListener(change->{
                if(change<0)pause();
            },new Handler(Looper.getMainLooper())).build();
        IntentFilter filter=new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY);
        if(Build.VERSION.SDK_INT>=33)registerReceiver(noisy,filter,Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(noisy,filter);
    }
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        if(intent==null){stopSelf();return START_NOT_STICKY;}
        String action=intent.getAction();
        if("open".equals(action)){
            Uri uri=intent.getData();
            if(uri==null||!"content".equals(uri.getScheme())){stopSelf();return START_NOT_STICKY;}
            releasePlayer();
            title=intent.getStringExtra("title");
            if(title==null||title.isEmpty())title="Local audio";
            artist="";phase="loading";
            startForeground(NOTIFICATION,notification());
            try{
                final MediaPlayer p=new MediaPlayer();player=p;
                p.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build());
                p.setWakeMode(this,PowerManager.PARTIAL_WAKE_LOCK);
                p.setDataSource(this,uri);
                p.setOnPreparedListener(prepared->{
                    if(player!=prepared)return;
                    // Audio-only documents: reject files with a video track.
                    try{
                        for(MediaPlayer.TrackInfo info:prepared.getTrackInfo())
                            if(info.getTrackType()==MediaPlayer.TrackInfo.MEDIA_TRACK_TYPE_VIDEO){fail();return;}
                    }catch(RuntimeException e){fail();return;}
                    ready=true;phase="paused";refresh();play();
                });
                p.setOnCompletionListener(completed->{if(player==completed){playing=false;phase="ended";releaseFocus();refresh();}});
                p.setOnErrorListener((failed,what,extra)->{if(player==failed)fail();return true;});
                p.prepareAsync();
            }catch(Exception ex){fail();}
        }else if("play".equals(action)){play();}
        else if("pause".equals(action)){pause();}
        else if("stop".equals(action)){stopSelf();}
        else{stopSelf();}
        return START_NOT_STICKY;
    }
    private void play(){
        if(!ready||player==null)return;
        if(!focused)focused=audio.requestAudioFocus(focus)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
        if(!focused){phase="paused";refresh();return;}
        try{if("ended".equals(phase))player.seekTo(0);player.start();playing=true;phase="playing";refresh();}
        catch(RuntimeException ex){fail();}
    }
    private void pause(){
        if(ready&&player!=null&&playing){
            try{player.pause();}catch(RuntimeException ex){fail();return;}
            playing=false;phase="paused";
        }
        releaseFocus();refresh();
    }
    private void seek(long value){
        if(!ready||player==null)return;
        try{player.seekTo((int)Math.max(0,Math.min(value,player.getDuration())));refresh();}
        catch(RuntimeException ex){fail();}
    }
    private void releaseFocus(){
        if(focused){audio.abandonAudioFocusRequest(focus);focused=false;}
    }
    private void releasePlayer(){
        ready=false;playing=false;releaseFocus();
        MediaPlayer old=player;player=null;
        if(old!=null)old.release();
    }
    private void fail(){releasePlayer();phase="error";refresh();}
    private PendingIntent command(String action,int code){
        return PendingIntent.getService(this,code,new Intent(this,MusicAudioService.class).setAction(action),
            PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
    }
    private Notification notification(){
        PendingIntent open=PendingIntent.getActivity(this,5222,new Intent(this,MainActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP|Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        return new Notification.Builder(this,CHANNEL).setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title).setContentText("isme.gg Music · Local audio").setContentIntent(open)
            .setVisibility(Notification.VISIBILITY_PUBLIC).setOngoing(playing).setOnlyAlertOnce(true)
            .addAction(new Notification.Action.Builder(playing?android.R.drawable.ic_media_pause:android.R.drawable.ic_media_play,
                playing?"Pause":"Play",command(playing?"pause":"play",5223)).build())
            .addAction(new Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel,"Stop",command("stop",5224)).build())
            .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken()).setShowActionsInCompactView(0,1)).build();
    }
    private void refresh(){
        if(session==null)return;
        int at=0,length=0;
        if(ready&&player!=null){try{at=player.getCurrentPosition();length=player.getDuration();}catch(RuntimeException ignored){}}
        session.setMetadata(new MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE,title)
            .putLong(MediaMetadata.METADATA_KEY_DURATION,length).build());
        int state=playing?PlaybackState.STATE_PLAYING:"loading".equals(phase)?PlaybackState.STATE_BUFFERING:
            "error".equals(phase)?PlaybackState.STATE_ERROR:PlaybackState.STATE_PAUSED;
        session.setPlaybackState(new PlaybackState.Builder().setActions(PlaybackState.ACTION_PLAY|PlaybackState.ACTION_PAUSE|
            PlaybackState.ACTION_PLAY_PAUSE|PlaybackState.ACTION_STOP|PlaybackState.ACTION_SEEK_TO)
            .setState(state,at,playing?1:0).build());
        getSystemService(NotificationManager.class).notify(NOTIFICATION,notification());
    }
    @Override public void onTaskRemoved(Intent root){stopSelf();}
    @Override public void onDestroy(){
        if(instance==this)instance=null;
        try{unregisterReceiver(noisy);}catch(IllegalArgumentException ignored){}
        releasePlayer();
        if(session!=null){session.setActive(false);session.release();session=null;}
        stopForeground(STOP_FOREGROUND_REMOVE);super.onDestroy();
    }
    @Override public IBinder onBind(Intent intent){return null;}
}

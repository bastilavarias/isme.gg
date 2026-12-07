package gg.isme.tv;

import android.app.*;
import android.content.*;
import android.media.*;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.*;

/** Foreground lifetime lease for the existing Flutter playback session.
 * No independent decoder or torrent is created. Activity destruction ends it. */
public final class BackgroundPlaybackService extends Service {
    private static final String CHANNEL="isme_playback";
    private static final int ID=5201;
    private static BackgroundPlaybackService instance;
    private static String title="isme.gg";
    private static boolean playing;
    private static long position,duration;
    private static float rate=1;
    private static java.util.function.Consumer<String> commands;
    private MediaSession session;
    private AudioManager audio;
    private AudioFocusRequest focus;
    private PowerManager.WakeLock wake;
    private boolean focused;
    static void attach(java.util.function.Consumer<String> listener){commands=listener;}
    static void detach(Context context){
        commands=null;playing=false;position=duration=0;title="isme.gg";rate=1;
        context.stopService(new Intent(context,BackgroundPlaybackService.class));
    }
    static void update(String name,boolean active,long at,long length,float speed){
        title=name;playing=active;position=Math.max(0,at);duration=Math.max(0,length);rate=speed;
        if(instance!=null)instance.refresh();
    }
    static boolean requestFocus(){
        return instance!=null&&instance.acquireFocus();
    }
    static void abandonFocus(){
        if(instance!=null)instance.releaseFocus();
    }
    private static void command(String action){
        if(commands!=null)commands.accept(action);
    }
    @Override public void onCreate(){
        super.onCreate();instance=this;
        NotificationManager manager=getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel(CHANNEL,"Media playback",NotificationManager.IMPORTANCE_LOW));
        session=new MediaSession(this,"isme.gg");
        session.setCallback(new MediaSession.Callback(){
            @Override public void onPlay(){command("play");}
            @Override public void onPause(){command("pause");}
            @Override public void onStop(){command("stop");}
            @Override public void onSeekTo(long pos){command("seek:"+Math.max(0,pos));}
        });
        session.setActive(true);
        audio=getSystemService(AudioManager.class);
        focus=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
            .setWillPauseWhenDucked(true)
            .setOnAudioFocusChangeListener(change->{
                if(change==AudioManager.AUDIOFOCUS_LOSS||change==AudioManager.AUDIOFOCUS_LOSS_TRANSIENT||
                   change==AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK)command("pause");
            },new Handler(Looper.getMainLooper())).build();
        PowerManager pm=getSystemService(PowerManager.class);
        wake=pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"isme:playback");
        wake.setReferenceCounted(false);
    }
    private boolean acquireFocus(){
        if(focused)return true;
        focused=audio.requestAudioFocus(focus)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
        return focused;
    }
    private void releaseFocus(){if(focused){audio.abandonAudioFocusRequest(focus);focused=false;}}
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        if(commands==null){stopSelf();return START_NOT_STICKY;}
        startForeground(ID,notification());
        String action=intent==null?null:intent.getAction();
        if("play".equals(action)||"pause".equals(action)||"stop".equals(action))command(action);
        refresh();return START_NOT_STICKY;
    }
    private PendingIntent action(String name,int code){
        return PendingIntent.getService(this,code,new Intent(this,BackgroundPlaybackService.class).setAction(name),
            PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
    }
    private Notification notification(){
        PendingIntent open=PendingIntent.getActivity(this,5202,new Intent(this,MainActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP|Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Builder(this,CHANNEL).setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title).setContentText(playing?"Playing":"Paused")
            .setContentIntent(open).setOnlyAlertOnce(true).setOngoing(playing)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(new Notification.Action.Builder(playing?android.R.drawable.ic_media_pause:android.R.drawable.ic_media_play,
                playing?"Pause":"Play",action(playing?"pause":"play",5203)).build())
            .addAction(new Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel,"Stop",action("stop",5204)).build())
            .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken()).setShowActionsInCompactView(0,1))
            .build();
    }
    private void refresh(){
        session.setMetadata(new MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE,title)
            .putLong(MediaMetadata.METADATA_KEY_DURATION,duration).build());
        session.setPlaybackState(new PlaybackState.Builder().setActions(PlaybackState.ACTION_PLAY|PlaybackState.ACTION_PAUSE|
            PlaybackState.ACTION_PLAY_PAUSE|PlaybackState.ACTION_STOP|PlaybackState.ACTION_SEEK_TO)
            .setState(playing?PlaybackState.STATE_PLAYING:PlaybackState.STATE_PAUSED,position,playing?rate:0).build());
        if(playing&&!wake.isHeld())wake.acquire(10*60*1000L);
        else if(!playing&&wake.isHeld())wake.release();
        getSystemService(NotificationManager.class).notify(ID,notification());
    }
    @Override public void onTaskRemoved(Intent root){command("stop");stopSelf();}
    @Override public void onDestroy(){
        if(instance==this)instance=null;
        releaseFocus();if(wake!=null&&wake.isHeld())wake.release();
        if(session!=null){session.setActive(false);session.release();}
        stopForeground(STOP_FOREGROUND_REMOVE);super.onDestroy();
    }
    @Override public IBinder onBind(Intent intent){return null;}
}

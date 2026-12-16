package gg.isme.tv;

import android.app.ActivityManager;
import android.content.Intent;
import android.net.Uri;
import android.content.pm.ActivityInfo;
import android.content.res.Configuration;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;
import android.view.View;
import android.view.WindowManager;
import java.util.HashMap;
import java.util.Map;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public final class MainActivity extends FlutterActivity {
    private volatile LocalCinemaServer cinema;
    private void askOfflineNotificationPermission() {
        if (android.os.Build.VERSION.SDK_INT >= 33 && !tv && foreground &&
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED &&
            !getPreferences(MODE_PRIVATE).getBoolean("offlineNotificationAsked", false)) {
            getPreferences(MODE_PRIVATE).edit().putBoolean("offlineNotificationAsked", true).apply();
            requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS}, 4106);
        }
    }
    private UpdateFlow updater;
    private boolean tv;
    private boolean mediaLease,pipEnabled,mediaPlaying;
    private MethodChannel mediaChannel,musicStreamChannel;
    private static final int PICK_SUBTITLE=4217;
    private static final int PICK_MUSIC=4219;
    private static final int PICK_LOCAL_AUDIO=4220;
    private MethodChannel.Result localAudioResult;
    private MethodChannel.Result musicBrowserResult;
    private static final int SAVE_HOLIDAY_QR=4218;
    private MethodChannel.Result holidayQrResult;
    private byte[] holidayQrBytes;

    private void saveHolidayQr(byte[] bytes,MethodChannel.Result result){
        if(tv){result.error("QR_SAVE","Saving is unavailable on TV.",null);return;}
        if(!HolidayQrExport.valid(bytes)){result.error("QR_SAVE","Invalid QR image.",null);return;}
        if(holidayQrResult!=null){result.error("BUSY","A save is already in progress.",null);return;}
        holidayQrResult=result;
        if(android.os.Build.VERSION.SDK_INT<29){
            holidayQrBytes=bytes;
            Intent intent=new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType(HolidayQrExport.MIME).putExtra(Intent.EXTRA_TITLE,HolidayQrExport.NAME);
            try{startActivityForResult(intent,SAVE_HOLIDAY_QR);}
            catch(RuntimeException e){holidayQrBytes=null;finishHolidayQr(null,"File picker unavailable.");}
            return;
        }
        new Thread(()->{
            try{HolidayQrExport.saveGallery(getApplicationContext(),bytes);
                runOnUiThread(()->finishHolidayQr("gallery",null));}
            catch(Exception e){runOnUiThread(()->finishHolidayQr(null,"Could not save QR to gallery."));}
        },"isme-holiday-qr").start();
    }

    private void finishHolidayQr(String status,String error){
        MethodChannel.Result pending=holidayQrResult;holidayQrResult=null;
        if(pending==null)return;
        if(error!=null)pending.error("QR_SAVE",error,null);else pending.success(status);
    }
    private MethodChannel.Result subtitlePickerResult;

    private void pickSubtitle(MethodChannel.Result result) {
        if(subtitlePickerResult!=null){result.error("BUSY","Subtitle picker already open",null);return;}
        Intent intent=new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        subtitlePickerResult=result;
        try{startActivityForResult(intent,PICK_SUBTITLE);}
        catch(RuntimeException e){subtitlePickerResult=null;result.error("PICKER","File picker unavailable",null);}
    }
    @Override protected void onActivityResult(int requestCode,int resultCode,Intent data){
        super.onActivityResult(requestCode,resultCode,data);
        if(requestCode==PICK_LOCAL_AUDIO){
            MethodChannel.Result pending=localAudioResult;localAudioResult=null;
            if(pending==null)return;
            Uri uri=resultCode==RESULT_OK&&data!=null?data.getData():null;
            if(uri==null){pending.success(false);return;}
            if(!"content".equals(uri.getScheme())){pending.error("AUDIO","Choose an audio document.",null);return;}
            try{
                String mime=getContentResolver().getType(uri);
                if(mime==null||!mime.startsWith("audio/")){pending.error("AUDIO","Choose an audio document.",null);return;}
                String name="Local audio";
                try(android.database.Cursor cursor=getContentResolver().query(uri,new String[]{android.provider.OpenableColumns.DISPLAY_NAME},null,null,null)){
                    if(cursor!=null&&cursor.moveToFirst()&&cursor.getString(0)!=null)name=cursor.getString(0);
                }
                if(name.length()>180)name=name.substring(0,180);
                Intent open=new Intent(this,MusicAudioService.class).setAction("open").setData(uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).putExtra("title",name);
                startForegroundService(open);pending.success(true);
            }catch(Exception e){pending.error("AUDIO","Could not open audio document.",null);}
            return;
        }
        if(requestCode==PICK_MUSIC){
            MethodChannel.Result pending=musicBrowserResult;musicBrowserResult=null;
            if(pending!=null){
                String id=resultCode==RESULT_OK&&data!=null?data.getStringExtra("videoId"):null;
                pending.success(id!=null&&id.matches("[A-Za-z0-9_-]{11}")?id:null);
            }
            return;
        }
        if(requestCode==SAVE_HOLIDAY_QR){
            byte[] bytes=holidayQrBytes;holidayQrBytes=null;
            if(holidayQrResult==null)return;
            if(resultCode!=RESULT_OK||data==null||data.getData()==null){finishHolidayQr(null,null);return;}
            Uri uri=data.getData();
            if(!"content".equals(uri.getScheme())||!HolidayQrExport.valid(bytes)){
                finishHolidayQr(null,"Invalid save destination.");return;
            }
            new Thread(()->{
                try{HolidayQrExport.write(getContentResolver(),uri,bytes);
                    runOnUiThread(()->finishHolidayQr("file",null));}
                catch(Exception e){runOnUiThread(()->finishHolidayQr(null,"Could not save QR image."));}
            },"isme-holiday-qr-file").start();
            return;
        }
        if(requestCode!=PICK_SUBTITLE||subtitlePickerResult==null)return;
        MethodChannel.Result pending=subtitlePickerResult;
        subtitlePickerResult=null;
        if(resultCode!=RESULT_OK||data==null||data.getData()==null){pending.success(null);return;}
        Uri uri=data.getData();
        if(!"content".equals(uri.getScheme())){pending.error("FILE","Unsupported document URI",null);return;}
        new Thread(()->{
            try(java.io.InputStream in=getContentResolver().openInputStream(uri);
                java.io.ByteArrayOutputStream out=new java.io.ByteArrayOutputStream()){
                if(in==null)throw new java.io.IOException("Document unavailable");
                byte[] chunk=new byte[4096];int count;
                while((count=in.read(chunk))!=-1){
                    if(out.size()+count>768*1024)throw new java.io.IOException("Subtitle too large");
                    out.write(chunk,0,count);
                }
                String text=out.toString("UTF-8");
                runOnUiThread(()->pending.success(text));
            }catch(Exception e){runOnUiThread(()->pending.error("FILE","Could not read subtitle document",null));}
        },"isme-subtitle-file").start();
    }
    private void updatePip(){
        if(tv||!getPackageManager().hasSystemFeature(android.content.pm.PackageManager.FEATURE_PICTURE_IN_PICTURE))return;
        try{
            android.app.PictureInPictureParams.Builder builder=new android.app.PictureInPictureParams.Builder()
                .setAspectRatio(new android.util.Rational(16,9));
            if(android.os.Build.VERSION.SDK_INT>=31)builder.setAutoEnterEnabled(mediaLease&&pipEnabled&&mediaPlaying&&!isInMultiWindowMode());
            setPictureInPictureParams(builder.build());
        }catch(RuntimeException ignored){}
    }
    @Override public void onUserLeaveHint(){
        super.onUserLeaveHint();
        if(!tv&&mediaLease&&pipEnabled&&mediaPlaying&&!isInMultiWindowMode()&&android.os.Build.VERSION.SDK_INT<31&&
            getPackageManager().hasSystemFeature(android.content.pm.PackageManager.FEATURE_PICTURE_IN_PICTURE)){
            try{enterPictureInPictureMode(new android.app.PictureInPictureParams.Builder()
                .setAspectRatio(new android.util.Rational(16,9)).build());}catch(RuntimeException ignored){}
        }
    }
    @Override public void onPictureInPictureModeChanged(boolean inPip,Configuration config){
        super.onPictureInPictureModeChanged(inPip,config);
        if(mediaChannel!=null)mediaChannel.invokeMethod("pip",inPip);
    }
    private void stopMediaLease(){
        if(!mediaLease)return;
        mediaLease=false;mediaPlaying=false;pipEnabled=false;
        BackgroundPlaybackService.detach(this);updatePip();
    }
    private static final String SCREEN_TAG = "IsmeScreenAwake";
    private static final int SCREEN_FLAG = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON;
    private static final long SCREEN_LEASE_MS = 45_000L;
    private static final long SCREEN_CHECK_MS = 5_000L;
    private final Handler screenHandler = new Handler(Looper.getMainLooper());
    private long screenLeaseUntil;
    private boolean foreground;
    private final Runnable screenCheck = this::applyPlaybackScreenFlag;

    private boolean applyPlaybackScreenFlag() {
        screenHandler.removeCallbacks(screenCheck);
        final long now = SystemClock.elapsedRealtime();
        final boolean active = foreground && screenLeaseUntil > now;
        final View decor = getWindow().getDecorView();
        final boolean windowOn = (getWindow().getAttributes().flags & SCREEN_FLAG) != 0;
        if (windowOn != active || decor.getKeepScreenOn() != active) {
            decor.setKeepScreenOn(active);
            if (active) getWindow().addFlags(SCREEN_FLAG);
            else getWindow().clearFlags(SCREEN_FLAG);
            Log.i(SCREEN_TAG, "Keep screen awake=" + active + " foreground=" + foreground);
        }
        if (active) screenHandler.postDelayed(screenCheck, Math.min(SCREEN_CHECK_MS, screenLeaseUntil - now));
        final boolean flagApplied = (getWindow().getAttributes().flags & SCREEN_FLAG) != 0;
        // Acknowledge enable only when both protections are set; acknowledge
        // disable only when both have been cleared.
        return active ? flagApplied && decor.getKeepScreenOn() : flagApplied || decor.getKeepScreenOn();
    }

    private boolean setPlaybackScreenOn(boolean active) {
        screenLeaseUntil = active ? SystemClock.elapsedRealtime() + SCREEN_LEASE_MS : 0;
        return applyPlaybackScreenFlag();
    }
    @Override protected void onCreate(Bundle state) {
        tv = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_TYPE_MASK)
            == Configuration.UI_MODE_TYPE_TELEVISION;
        super.onCreate(state);
        if (tv) {
            setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
            getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN
                | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
        }
        updater = new UpdateFlow(this);
    }
    @Override public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        io.flutter.plugin.common.BinaryMessenger messenger = engine.getDartExecutor().getBinaryMessenger();
        new MethodChannel(messenger, "gg.isme/library",
                io.flutter.plugin.common.StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler((call, result) -> {
                try (CatalogCache database = new CatalogCache(getApplicationContext())) {
                    UserLibrary library = new UserLibrary(database, call.argument("profileId"));
                    switch (call.method) {
                        case "open":
                            result.success(library.open());
                            break;
                        case "clearIdlePlaybackCache":
                            LocalCinemaServer playback = cinema;
                            if (playback != null && !playback.clearIdlePlaybackCache()) {
                                result.error("CACHE_BUSY", "Playback cache is busy or could not be cleared", null);
                            } else { result.success(null); }
                            break;
                        case "clearCatalogCache":
                            database.getWritableDatabase().delete("entries", null, null);
                            result.success(null);
                            break;
                        case "clearHistory":
                            library.clearHistory();
                            result.success(null);
                            break;
                        case "clearProfile":
                            library.clearProfile();
                            result.success(null);
                            break;
                        case "readBookmarks":
                            result.success(library.readBookmarks());
                            break;
                        case "bookmark":
                            library.saveBookmark(call.argument("id"), call.argument("payload"));
                            result.success(null);
                            break;
                        case "history":
                            library.saveHistory(call.argument("id"), call.argument("payload"));
                            result.success(null);
                            break;
                        default: result.notImplemented();
                    }
                } catch (Exception e) {
                    result.error("LIBRARY", "Could not access local library database", null);
                }
            });
        new MethodChannel(messenger,"gg.isme/holiday_qr").setMethodCallHandler((call,result)->{
            if(!"save".equals(call.method)){result.notImplemented();return;}
            Object bytes=call.arguments;
            saveHolidayQr(bytes instanceof byte[]?(byte[])bytes:null,result);
        });
        new MethodChannel(messenger,"gg.isme/offline_external").setMethodCallHandler((call,result)->{
            if(tv){result.error("OFFLINE","Offline mode unavailable on TV",null);return;}
            if(!"open".equals(call.method)){result.notImplemented();return;}
            try{
                Uri uri=new OfflineMediaStore(this).externalUri(call.argument("path"));
                Intent view=new Intent(Intent.ACTION_VIEW);
                view.setDataAndType(uri,"video/*");
                view.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                view.setClipData(android.content.ClipData.newRawUri("Video",uri));
                startActivity(Intent.createChooser(view,"Open video with"));
                result.success(null);
            }catch(Exception e){result.error("OFFLINE","No compatible player or local video unavailable.",null);}
        });
        new MethodChannel(messenger,"gg.isme/offline_ui").setMethodCallHandler((call,result)->{
            if(tv){result.error("OFFLINE","Offline mode unavailable on TV",null);return;}
            // Ask only after the worker has a foreground lease, not before
            // its user-initiated service start (permission UI can pause us).
            if(OfflineDownloadService.active())askOfflineNotificationPermission();
            OfflineDownloadRuntime.get(getApplicationContext()).request(call.method,call.arguments,result);
        });
        mediaChannel=new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"gg.isme/background_playback");
        mediaChannel.setMethodCallHandler((call,result)->{
            if(tv){result.success(false);return;}
            try{
                switch(call.method){
                    case "start":
                        if(!mediaLease){
                            MusicStreamService.control(this,"stop",0,0);
                            MusicAudioService.control(this,"stop",0);
                            BackgroundPlaybackService.attach(action->mediaChannel.invokeMethod("command",action));
                            mediaLease=true;
                            startForegroundService(new Intent(this,BackgroundPlaybackService.class));
                        }
                        pipEnabled=Boolean.TRUE.equals(call.argument("pip"));updatePip();result.success(true);break;
                    case "focus":result.success(mediaLease&&BackgroundPlaybackService.requestFocus());break;
                    case "abandonFocus":BackgroundPlaybackService.abandonFocus();result.success(true);break;
                    case "update":
                        if(mediaLease){
                            String title=call.argument("title");
                            Number pos=call.argument("position"),length=call.argument("duration"),speed=call.argument("rate");
                            mediaPlaying=Boolean.TRUE.equals(call.argument("playing"));
                            BackgroundPlaybackService.update(title==null?"isme.gg":title,mediaPlaying,
                                pos==null?0:pos.longValue(),length==null?0:length.longValue(),speed==null?1:speed.floatValue());
                            updatePip();
                        }
                        result.success(mediaLease);break;
                    case "stop":stopMediaLease();result.success(true);break;
                    default:result.notImplemented();
                }
            }catch(RuntimeException e){stopMediaLease();result.success(false);}
        });
        new EmbeddedSubtitleBridge(engine).install();
        musicStreamChannel=new MethodChannel(messenger,"gg.isme/stream_music");
        MusicStreamService.attach((id,response)->musicStreamChannel.invokeMethod("resolve",id,new MethodChannel.Result(){
            @Override public void success(Object value){if(value instanceof String)response.success((String)value);else response.failure("AUDIO_RESOLUTION_FAILED");}
            @Override public void error(String code,String message,Object details){response.failure(code);}
            @Override public void notImplemented(){response.failure("AUDIO_RESOLUTION_FAILED");}
        }));
        musicStreamChannel.setMethodCallHandler((call,result)->{
            if(tv){result.error("MUSIC","Music is mobile only.",null);return;}
            switch(call.method){
                case "start":
                    String raw=call.argument("queue");
                    if(!foreground||mediaLease||!MusicStreamService.validQueue(raw)){result.error("MUSIC","Invalid or unavailable music queue.",null);return;}
                    try{
                        MusicAudioService.control(this,"stop",0);
                        startForegroundService(new Intent(this,MusicStreamService.class).setAction("queue").putExtra("queue",raw));result.success(null);
                    }catch(RuntimeException e){result.error("MUSIC","Could not start music.",null);}
                    return;
                case "enqueueNext":result.success(MusicStreamService.enqueueNext(call.argument("track")));return;
                case "state":result.success(MusicStreamService.snapshot());return;
                case "command":
                    String action=call.argument("action");Number value=call.argument("value"),other=call.argument("other");
                    if(action==null){result.error("MUSIC","Invalid command",null);return;}
                    MusicStreamService.control(this,action,value==null?0:value.intValue(),other==null?0:other.intValue());result.success(null);return;
                default:result.notImplemented();
            }
        });
        new MethodChannel(messenger,"gg.isme/local_music").setMethodCallHandler((call,result)->{
            if(tv){result.error("AUDIO","Local audio is mobile only.",null);return;}
            switch(call.method){
                case "pick":
                    if(!foreground||localAudioResult!=null||mediaLease){result.error("AUDIO","Audio picker unavailable during another playback session.",null);return;}
                    MusicStreamService.control(this,"stop",0,0);
                    localAudioResult=result;
                    try{startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("audio/*").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),PICK_LOCAL_AUDIO);}
                    catch(RuntimeException e){localAudioResult=null;result.error("AUDIO","Audio picker unavailable.",null);}
                    return;
                case "state":result.success(MusicAudioService.snapshot());return;
                case "play":case "pause":case "stop":case "seek":
                    Number at=call.argument("position");
                    MusicAudioService.control(this,call.method,at==null?0:at.longValue());result.success(true);return;
                default:result.notImplemented();
            }
        });
        new MethodChannel(messenger,"gg.isme/music_addon").setMethodCallHandler((call,result)->{
            if ("appId".equals(call.method)) { result.success(getPackageName()); return; }
            if ("shareTrack".equals(call.method)) {
                String id=call.argument("id");
                if(tv||!foreground||id==null||!id.matches("[A-Za-z0-9_-]{11}")){
                    result.error("MUSIC_SHARE","Invalid track",null);return;
                }
                try{
                    Intent share=new Intent(Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT,"https://www.youtube.com/watch?v="+id);
                    startActivity(Intent.createChooser(share,"Share track"));result.success(null);
                }catch(RuntimeException e){result.error("MUSIC_SHARE","Sharing unavailable",null);}
                return;
            }
            if ("catalogCredentials".equals(call.method)) {
                Map<String,String> config=new HashMap<>();
                if(!tv&&!BuildConfig.MUSIC_CATALOG_KEY.isEmpty()){
                    try{
                        android.content.pm.PackageInfo info=getPackageManager().getPackageInfo(getPackageName(),android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES);
                        android.content.pm.Signature[] signers=info.signingInfo==null?null:info.signingInfo.getApkContentsSigners();
                        if(signers!=null&&signers.length==1){
                            byte[] digest=java.security.MessageDigest.getInstance("SHA-1").digest(signers[0].toByteArray());
                            StringBuilder cert=new StringBuilder();
                            for(byte b:digest)cert.append(String.format(java.util.Locale.ROOT,"%02X",b&0xff));
                            config.put("key",BuildConfig.MUSIC_CATALOG_KEY);
                            config.put("packageName",getPackageName());
                            config.put("certificate",cert.toString());
                        }
                    }catch(Exception ignored){}
                }
                result.success(config);return;
            }
            if (!"openBrowser".equals(call.method)) {result.notImplemented();return;}
            Object destination=call.argument("destination"), fallback=call.argument("fallback"), rules=call.argument("rules");
            if(tv || !foreground || !(destination instanceof String) ||
                !MusicFilterPolicy.allowedNavigation((String)destination) || "about:blank".equals(destination)) {
                result.error("MUSIC_DESTINATION","Unsupported Music destination",null);return;
            }
            try {
                Intent intent=new Intent(this,MusicBrowserActivity.class);
                intent.putExtra("destination",(String)destination);
                if(fallback instanceof String && MusicFilterPolicy.allowedNavigation((String)fallback))intent.putExtra("fallback",(String)fallback);
                if(rules instanceof String && ((String)rules).length()<=16384)intent.putExtra("rules",(String)rules);
                if(musicBrowserResult!=null){result.error("BUSY","Music browser already open",null);return;}
                musicBrowserResult=result;
                startActivityForResult(intent,PICK_MUSIC);
            } catch(RuntimeException ex){musicBrowserResult=null;result.error("MUSIC_BROWSER","Could not open Music browser",null);}
        });
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "gg.isme/native")
            .setMethodCallHandler((call, result) -> {
                if ("connect".equals(call.method)) {
                    try {
                        if (cinema == null) cinema = new LocalCinemaServer(this, false);
                        Map<String,Object> info = new HashMap<>();
                        info.put("origin", cinema.url()); info.put("token", cinema.token()); info.put("tv", tv);
                        // Match the Android emulator's known build signatures;
                        // never infer virtualization from CPU architecture alone.
                        String fingerprint=android.os.Build.FINGERPRINT.toLowerCase(java.util.Locale.ROOT);
                        String model=android.os.Build.MODEL.toLowerCase(java.util.Locale.ROOT);
                        String hardware=android.os.Build.HARDWARE.toLowerCase(java.util.Locale.ROOT);
                        info.put("emulator",fingerprint.startsWith("generic")||fingerprint.contains("sdk_gphone")||
                            model.contains("sdk_gphone")||model.contains("sdk_google")||model.contains("sdk google")||
                            model.contains("google_sdk")||model.contains("android sdk built for")||
                            hardware.equals("goldfish")||hardware.equals("ranchu"));
                        ActivityManager memoryManager = (ActivityManager)getSystemService(ACTIVITY_SERVICE);
                        if(memoryManager != null) {
                            ActivityManager.MemoryInfo memory = new ActivityManager.MemoryInfo();
                            memoryManager.getMemoryInfo(memory);
                            info.put("ramMiB", memory.totalMem / (1024L*1024L));
                            info.put("lowRam", memoryManager.isLowRamDevice());
                            info.put("memoryPressure", memory.lowMemory);
                        }
                        info.put("versionName", BuildConfig.VERSION_NAME);
                        info.put("versionCode", BuildConfig.VERSION_CODE);
                        android.content.pm.PackageInfo installed = getPackageManager().getPackageInfo(getPackageName(), 0);
                        info.put("isUpgrade", installed.lastUpdateTime > installed.firstInstallTime);
                        result.success(info);
                    } catch (Exception e) { result.error("ENGINE", "Could not start local playback engine", null); }
                } else if ("readMetadataCredential".equals(call.method)) {
                    result.success(MetadataCredential.read(this));
                } else if ("saveMetadataCredential".equals(call.method)) {
                    try{
                        String credential=call.argument("token");
                        MetadataCredential.save(this,credential==null?"":credential);
                        result.success(null);
                    }catch(Exception e){result.error("CREDENTIAL","Could not save metadata credential",null);}
                } else if ("updateDirectBuffer".equals(call.method)) {
                    String uri = call.argument("uri");
                    if (uri != null) DirectMediaProvider.updateBuffer(Uri.parse(uri), Boolean.TRUE.equals(call.argument("urgent")));
                    result.success(null);
                } else if ("finishDirectStartup".equals(call.method)) {
                    String uri = call.argument("uri");
                    if (uri != null) DirectMediaProvider.finishStartup(Uri.parse(uri));
                    result.success(null);
                } else if ("cancelDirectReads".equals(call.method)) {
                    String uri = call.argument("uri");
                    if (uri != null) DirectMediaProvider.cancel(Uri.parse(uri));
                    result.success(null);
                } else if ("pickSubtitle".equals(call.method)) {
                    pickSubtitle(result);
                } else if ("memoryDiagnostics".equals(call.method)) {
                    ActivityManager manager = (ActivityManager)getSystemService(ACTIVITY_SERVICE);
                    Map<String,Object> data = new HashMap<>();
                    if(manager != null) {
                        ActivityManager.MemoryInfo memory = new ActivityManager.MemoryInfo();
                        manager.getMemoryInfo(memory);
                        data.put("availableMiB", memory.availMem / (1024L*1024L));
                        data.put("lowMemory", memory.lowMemory);
                    }
                    result.success(data);
                } else if ("audioDiagnostics".equals(call.method)) {
                    android.media.AudioManager audio = (android.media.AudioManager)getSystemService(AUDIO_SERVICE);
                    Map<String,Object> data = new HashMap<>();
                    if (audio != null) {
                        data.put("sampleRate", audio.getProperty(android.media.AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE));
                        data.put("framesPerBuffer", audio.getProperty(android.media.AudioManager.PROPERTY_OUTPUT_FRAMES_PER_BUFFER));
                        data.put("musicVolume", audio.getStreamVolume(android.media.AudioManager.STREAM_MUSIC));
                    }
                    result.success(data);
                } else if ("checkUpdates".equals(call.method)) {
                    if (updater == null || !updater.configured()) {
                        result.error("NOT_CONFIGURED", "Updates are disabled in this build", null);
                    } else { updater.check(true); result.success(null); }
                } else if ("setSupportUiActive".equals(call.method)) {
                    if (updater != null) updater.supportUi(Boolean.TRUE.equals(call.argument("active")));
                    result.success(null);
                } else if ("openIssueReport".equals(call.method)) {
                    try {
                        startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/bastilavarias/isme.gg/issues/new")));
                        result.success(null);
                    } catch (Exception e) { result.error("BROWSER", "No browser available", null); }
                } else if ("clearLocalData".equals(call.method)) {
                    // An operating-system reset would destroy every local profile.
                    // The Flutter profile session now owns scoped reset coordination.
                    result.error("PROFILE_REQUIRED", "Select a profile before clearing local data", null);
                } else if ("setPlaybackScreenOn".equals(call.method)) {
                    result.success(setPlaybackScreenOn(Boolean.TRUE.equals(call.argument("active"))));
                } else if ("setPlaybackActive".equals(call.method)) {
                    if (updater != null) updater.playback(Boolean.TRUE.equals(call.argument("active")));
                    result.success(null);
                } else { result.notImplemented(); }
            });
    }
    @Override protected void onResume() { super.onResume(); foreground = true; applyPlaybackScreenFlag(); if (updater != null) updater.resume(); }
    @Override protected void onPause() { foreground = false; applyPlaybackScreenFlag(); if (updater != null) updater.pause(); super.onPause(); }
    @Override protected void onStop() { screenLeaseUntil = 0; applyPlaybackScreenFlag(); super.onStop(); }
    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus && foreground && screenLeaseUntil > SystemClock.elapsedRealtime()) applyPlaybackScreenFlag();
    }
    @Override protected void onDestroy() {
        if(subtitlePickerResult!=null){subtitlePickerResult.success(null);subtitlePickerResult=null;}
        if(musicBrowserResult!=null){musicBrowserResult.success(null);musicBrowserResult=null;}
        foreground = false;
        screenLeaseUntil = 0;
        applyPlaybackScreenFlag();
        screenHandler.removeCallbacks(screenCheck);
        MusicStreamService.control(this,"stop",0,0);
        MusicStreamService.detach();
        if(musicStreamChannel!=null)musicStreamChannel.setMethodCallHandler(null);
        stopMediaLease();
        if(mediaChannel!=null)mediaChannel.setMethodCallHandler(null);
        if (updater != null) updater.close();
        if (cinema != null) cinema.close();
        super.onDestroy();
    }
}

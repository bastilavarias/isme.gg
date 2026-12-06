package gg.isme.tv;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;
import io.flutter.FlutterInjector;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMethodCodec;

/** Process-scoped queue runtime. The foreground service protects the worker,
 * not the visible Activity. Reopening the app attaches a fresh UI to the same
 * single writer; no Activity or playback engine is retained by this runtime. */
final class OfflineDownloadRuntime {
    private static OfflineDownloadRuntime instance;
    private final Context app;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ArrayList<Runnable> waiting = new ArrayList<>();
    private FlutterEngine engine;
    private MethodChannel commands;
    private boolean ready, failed;
    private volatile LocalCinemaServer cinema;
    private volatile boolean leased;
    private final java.util.concurrent.ExecutorService mediaIO=java.util.concurrent.Executors.newSingleThreadExecutor();
    private OfflineDownloadRuntime(Context context) { app=context.getApplicationContext(); }

    // Accessed from the main thread only.
    static OfflineDownloadRuntime get(Context context) {
        if(instance==null) instance=new OfflineDownloadRuntime(context);
        return instance;
    }

    void request(String method, Object args, MethodChannel.Result result) {
        if(OfflineDownloadService.isTelevision(app)){
            result.error("OFFLINE","Offline mode unavailable on TV",null);return;
        }
        Runnable command=()->{
            if(failed){result.error("OFFLINE","Could not start download worker",null);return;}
            commands.invokeMethod(method,args,result);
        };
        if(ready||failed){command.run();return;}
        waiting.add(command);
        if(engine==null)start();
    }

    private void finishInit(boolean success) {
        if(ready||failed)return;
        ready=success;failed=!success;
        ArrayList<Runnable> queued=new ArrayList<>(waiting);
        waiting.clear();
        for(Runnable action:queued)action.run();
    }

    private void start() {
        try{
            engine=new FlutterEngine(app,null,false);
            var messenger=engine.getDartExecutor().getBinaryMessenger();
            commands=new MethodChannel(messenger,"gg.isme/offline_worker");
            MethodChannel transfer=new MethodChannel(messenger,"gg.isme/offline",
                StandardMethodCodec.INSTANCE,messenger.makeBackgroundTaskQueue());
            transfer.setMethodCallHandler((call,result)->{
                try{
                    if(OfflineDownloadService.isTelevision(app))throw new IllegalStateException("Offline mode unavailable");
                    switch(call.method){
                        case "ready":main.post(()->finishInit(true));result.success(null);break;
                        case "initError":main.post(()->finishInit(false));result.success(null);break;
                        case "credential":result.success(MetadataCredential.read(app));break;
                        case "beginQueue":
                            OfflineDownloadService.begin(app);leased=true;result.success(null);break;
                        case "endQueue":
                            // Each transfer already stops the torrent. Keep the idle engine so
                            // its cleanup fence and monotonically increasing session IDs survive resume.
                            leased=false;OfflineDownloadService.end(app);result.success(null);break;
                        case "queueProgress":
                            Number percent=call.argument("percent"),queued=call.argument("queued");
                            OfflineDownloadService.progress(percent==null?-1:percent.intValue(),queued==null?0:queued.intValue());
                            result.success(null);break;
                        case "info":result.success(info());break;
                        case "publishMedia":
                        case "readMedia":
                        case "deleteMedia":
                            mediaIO.execute(()->{
                                try{
                                    OfflineMediaStore media=new OfflineMediaStore(app);
                                    Number size=call.argument("size");
                                    switch(call.method){
                                        case "publishMedia":result.success(media.publish(call.argument("id"),call.argument("extension"),call.argument("name"),size.longValue(),call.argument("digest")));break;
                                        case "readMedia":result.success(media.readable(call.argument("id"),call.argument("locator"),size.longValue()));break;
                                        case "deleteMedia":media.delete(call.argument("id"),call.argument("locator"));result.success(null);break;
                                    }
                                }catch(Exception e){
                                    Log.w("IsmeOffline",call.method+" failed: "+e.getClass().getSimpleName());
                                    result.error("OFFLINE","Shared storage unavailable. Original file retained when possible.",null);
                                }
                            });break;
                        case "connect":result.success(connect());break;
                        case "start":
                            if(!leased||!OfflineDownloadService.active()||cinema==null)throw new IllegalStateException("Offline engine unavailable");
                            cinema.startOffline(new org.json.JSONObject((Map<?,?>)call.arguments));
                            result.success(null);break;
                        case "stop":if(cinema!=null)cinema.stopTransfer();result.success(null);break;
                        default:result.notImplemented();
                    }
                }catch(Exception e){
                    // Do not log credentials, source identifiers or loopback tokens.
                    Log.w("IsmeOffline",call.method+" failed: "+e.getClass().getSimpleName());
                    result.error("OFFLINE","Offline transfer unavailable",null);
                }
            });
            OfflineDownloadService.setPauseListener(()->transfer.invokeMethod("pauseQueue",null));
            var loader=FlutterInjector.instance().flutterLoader();
            engine.getDartExecutor().executeDartEntrypoint(
                new DartExecutor.DartEntrypoint(loader.findAppBundlePath(),"offlineWorkerMain"));
            main.postDelayed(()->finishInit(false),60_000);
        }catch(Exception e){
            Log.w("IsmeOffline","Worker initialization failed: "+e.getClass().getSimpleName());
            finishInit(false);
        }
    }

    private Map<String,Object> connect() throws Exception {
        if(!leased||!OfflineDownloadService.active())throw new IllegalStateException("Download service unavailable");
        if(cinema==null)cinema=new LocalCinemaServer(app,false,new java.io.File(app.getCacheDir(),"offline-worker"),false);
        Map<String,Object> result=new HashMap<>();
        result.put("origin",cinema.url());result.put("token",cinema.token());
        return result;
    }
    private Map<String,Object> info(){
        if(leased&&!OfflineDownloadService.active())throw new IllegalStateException("Download service interrupted");
        java.io.File path=new java.io.File(app.getFilesDir(),"offline-v1");
        android.net.ConnectivityManager cm=(android.net.ConnectivityManager)app.getSystemService(Context.CONNECTIVITY_SERVICE);
        android.net.NetworkCapabilities cap=cm==null?null:cm.getNetworkCapabilities(cm.getActiveNetwork());
        Map<String,Object> result=new HashMap<>();
        result.put("path",path.getAbsolutePath());
        result.put("sharedMedia",OfflineMediaStore.supported());
        result.put("availableBytes",StorageBudget.available(app.getFilesDir().getUsableSpace(),app.getFilesDir().getTotalSpace()));
        result.put("wifi",cap!=null&&(cap.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI)||cap.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET)));
        return result;
    }
}

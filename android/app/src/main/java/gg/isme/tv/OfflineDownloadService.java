package gg.isme.tv;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;

/**
 * A user-initiated data-sync foreground lease for the existing verified
 * offline queue. The Flutter coordinator owns the manifest and file writes.
 * Activity destruction and task removal do not stop the queue. Force-stopping
 * the process leaves resumable files.
 */
public final class OfflineDownloadService extends Service {
    private static final String CHANNEL = "isme_offline_downloads";
    private static final String PAUSE = "gg.isme.offline.PAUSE";
    private static final int NOTIFICATION_ID = 4061;
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static volatile OfflineDownloadService current;
    private static volatile CompletableFuture<Void> pending;
    private static volatile Runnable pauseListener;
    private volatile boolean normalStop;
    private volatile boolean interrupted;
    private PowerManager.WakeLock wakeLock;

    static void setPauseListener(Runnable listener) { pauseListener = listener; }
    static boolean active() { OfflineDownloadService service=current; return service!=null&&!service.normalStop&&!service.interrupted; }

    static boolean isTelevision(Context context) {
        return (context.getResources().getConfiguration().uiMode & android.content.res.Configuration.UI_MODE_TYPE_MASK)
            == android.content.res.Configuration.UI_MODE_TYPE_TELEVISION;
    }

    // Called from the MethodChannel background task queue, never the UI thread.
    static void begin(Context context) throws Exception {
        if (isTelevision(context)) throw new IllegalStateException("Offline mode unavailable on TV");
        CompletableFuture<Void> ready = new CompletableFuture<>();
        pending = ready;
        try {
            context.startForegroundService(new Intent(context, OfflineDownloadService.class));
            ready.get(4, TimeUnit.SECONDS);
        } finally {
            if (pending == ready) pending = null;
        }
    }

    static void end(Context context) {
        OfflineDownloadService service = current;
        if (service != null) service.normalStop = true;
        context.stopService(new Intent(context, OfflineDownloadService.class));
    }

    static void progress(int percent, int queued) {
        MAIN.post(() -> {
            OfflineDownloadService service = current;
            if (service != null && active()) {
                NotificationManager manager = service.getSystemService(NotificationManager.class);
                try { if (manager != null) manager.notify(NOTIFICATION_ID, service.notification(percent, queued)); }
                catch (SecurityException ignored) { /* Transfers can run without drawer notification permission. */ }
            }
        });
    }

    private Notification notification(int percent, int queued) {
        Intent open = new Intent(this, MainActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent openApp = PendingIntent.getActivity(this, 0, open,
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        PendingIntent pause = PendingIntent.getService(this, 1,
            new Intent(this, OfflineDownloadService.class).setAction(PAUSE),
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        String status = percent < 0 ? "Preparing offline media" : "Downloading · " + percent + "%";
        if (queued > 0) status += " · " + queued + " queued";
        Notification.Builder builder = new Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("isme.gg downloads")
            .setContentText(status)
            .setContentIntent(openApp)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setProgress(100, Math.max(0, Math.min(100, percent)), percent < 0)
            .addAction(new Notification.Action.Builder(android.R.drawable.ic_media_pause, "Pause all", pause).build());
        if (Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        return builder.build();
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && PAUSE.equals(intent.getAction())) {
            interruptQueue();
            return START_NOT_STICKY;
        }
        CompletableFuture<Void> ready = pending;
        try {
            NotificationManager manager = getSystemService(NotificationManager.class);
            if (manager == null) throw new IllegalStateException("Notification manager unavailable");
            manager.createNotificationChannel(new NotificationChannel(CHANNEL, "Offline downloads", NotificationManager.IMPORTANCE_LOW));
            if (Build.VERSION.SDK_INT >= 29)
                startForeground(NOTIFICATION_ID, notification(-1, 0), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
            else startForeground(NOTIFICATION_ID, notification(-1, 0));
            normalStop = false;
            interrupted = false;
            current = this;
            PowerManager power = getSystemService(PowerManager.class);
            if (power != null && wakeLock == null) {
                wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "isme:offline-download");
                wakeLock.setReferenceCounted(false);
                wakeLock.acquire(TimeUnit.HOURS.toMillis(6));
            }
            if (ready == null) { normalStop = true; stopSelf(); }
            else ready.complete(null);
        } catch (Exception error) {
            if (ready != null) ready.completeExceptionally(error);
            normalStop = true;
            stopSelf();
        }
        return START_NOT_STICKY;
    }

    private void interruptQueue() {
        if (!interrupted) {
            interrupted = true;
            Runnable listener = pauseListener;
            if (listener != null) listener.run();
        }
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    // Android 15+ dataSync foreground-service time budget.
    @Override public void onTimeout(int startId, int fgsType) { interruptQueue(); }
    @Override public void onTaskRemoved(Intent rootIntent) { super.onTaskRemoved(rootIntent); }

    @Override public void onDestroy() {
        if (current == this) {
            current = null;
            if (!normalStop && !interrupted) {
                Runnable listener = pauseListener;
                if (listener != null) listener.run();
            }
        }
        if (wakeLock != null && wakeLock.isHeld()) wakeLock.release();
        wakeLock = null;
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }
}

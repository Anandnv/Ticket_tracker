package com.dexterous.flutterlocalnotifications;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.media.AudioAttributes;
import android.media.MediaPlayer;
import android.media.RingtoneManager;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.util.Log;

import androidx.annotation.Nullable;
import androidx.core.app.NotificationCompat;
import androidx.core.content.ContextCompat;

import java.util.HashSet;
import java.util.Set;

/** App-specific addition: alarm playback is independent of notification sounds. */
public final class AlarmPlaybackService extends Service {
  private static final String TAG = "TravelAlarmPlayback";
  private static final String AUDIO_CHANNEL = "travel_alarm_playback_v1";
  private static final String ERROR_CHANNEL = "travel_alarm_playback_errors_v1";
  private static final String ACTION_START = "travel_alarm.START";
  private static final String ACTION_STOP_ALL = "travel_alarm.STOP_ALL";
  private static final String EXTRA_ID = "notification_id";
  private static final int FOREGROUND_ID = 9001; // Outside daily/ticket/snooze IDs.
  @Nullable private static AlarmPlaybackService active;
  // Receivers and service callbacks run on the main thread. Tracking requests
  // prevents an immediate Stop tap racing a not-yet-started service.
  private static final Set<Integer> requested = new HashSet<>();

  private final Handler handler = new Handler(Looper.getMainLooper());
  private final AlarmRingTimer expirations = new AlarmRingTimer(
      new AlarmRingTimer.Scheduler() {
        @Override public void postDelayed(Runnable task, long delayMillis) {
          handler.postDelayed(task, delayMillis);
        }
        @Override public void remove(Runnable task) { handler.removeCallbacks(task); }
      }, this::finishAlarm);
  @Nullable private MediaPlayer player;
  private int lastStartId;

  /** Called by the existing scheduler, including for snoozed alarms. */
  static void startForNotification(Context context, int notificationId) {
    Intent intent = new Intent(context, AlarmPlaybackService.class)
        .setAction(ACTION_START).putExtra(EXTRA_ID, notificationId);
    requested.add(notificationId);
    try {
      ContextCompat.startForegroundService(context, intent);
    } catch (RuntimeException error) {
      requested.remove(notificationId);
      Log.e(TAG, "Android refused to start alarm playback", error);
      showPlaybackError(context, notificationId);
    }
  }

  /** Stop just the corresponding alarm; others may be ringing simultaneously. */
  static void stopForNotification(int notificationId) {
    requested.remove(notificationId);
    AlarmPlaybackService service = active;
    if (service != null) service.finishAlarm(notificationId);
  }

  @Override public void onCreate() {
    super.onCreate();
    active = this;
  }

  @Override public int onStartCommand(@Nullable Intent intent, int flags, int startId) {
    lastStartId = startId;
    if (intent == null || ACTION_STOP_ALL.equals(intent.getAction())) {
      stopAll();
      return START_NOT_STICKY;
    }
    if (!ACTION_START.equals(intent.getAction()) || !intent.hasExtra(EXTRA_ID)) {
      stopAll();
      return START_NOT_STICKY;
    }
    int id = intent.getIntExtra(EXTRA_ID, -1);
    if (!requested.contains(id)) {
      if (expirations.isEmpty()) stopSelf(startId);
      return START_NOT_STICKY;
    }
    try {
      Notification foreground = foregroundNotification();
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        startForeground(FOREGROUND_ID, foreground, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
      } else {
        startForeground(FOREGROUND_ID, foreground);
      }
      expirations.start(id);
      if (player == null) startAudio(id);
    } catch (Exception error) {
      Log.e(TAG, "Could not play reminder alarm", error);
      showPlaybackError(this, id);
      finishAlarm(id);
    }
    return START_NOT_STICKY;
  }

  private void startAudio(int id) throws Exception {
    Uri alarm = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);
    if (alarm == null) throw new IllegalStateException("No default alarm tone is configured");
    MediaPlayer candidate = new MediaPlayer();
    try {
      candidate.setAudioAttributes(new AudioAttributes.Builder()
          .setUsage(AudioAttributes.USAGE_ALARM)
          .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build());
      // Keep the process awake so the one-minute stop timer also runs while
      // the screen is off. The wake lock is released with the MediaPlayer.
      candidate.setWakeMode(this, PowerManager.PARTIAL_WAKE_LOCK);
      candidate.setDataSource(this, alarm);
      candidate.setLooping(true);
      candidate.setOnErrorListener((ignored, what, extra) -> {
        Log.e(TAG, "Alarm playback failed: " + what + "/" + extra);
        showPlaybackError(this, id);
        stopAll();
        return true;
      });
      candidate.prepare();
      candidate.start();
      player = candidate;
    } catch (Exception error) {
      candidate.release();
      throw error;
    }
  }

  private void finishAlarm(int id) {
    requested.remove(id);
    expirations.cancel(id);
    if (expirations.isEmpty()) stopServiceIfIdle();
  }

  private void stopAll() {
    requested.clear();
    expirations.cancelAll();
    stopServiceIfIdle();
  }

  private void stopServiceIfIdle() {
    releaseAudio();
    stopForeground(true);
    // Do not stop a newer alarm request that is already queued for delivery.
    stopSelfResult(lastStartId);
  }

  private void releaseAudio() {
    MediaPlayer current = player;
    player = null;
    if (current != null) {
      try { current.stop(); } catch (IllegalStateException ignored) { }
      current.release();
    }
  }

  @Override public void onDestroy() {
    // A newer service start may already be queued; retain its requested ID.
    expirations.cancelAll();
    releaseAudio();
    if (active == this) active = null;
    super.onDestroy();
  }

  @Nullable @Override public IBinder onBind(Intent intent) { return null; }

  private Notification foregroundNotification() {
    NotificationManager manager = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      NotificationChannel channel = new NotificationChannel(
          AUDIO_CHANNEL, "Active alarm playback", NotificationManager.IMPORTANCE_LOW);
      channel.setSound(null, null);
      manager.createNotificationChannel(channel);
    }
    int flags = PendingIntent.FLAG_UPDATE_CURRENT;
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) flags |= PendingIntent.FLAG_IMMUTABLE;
    PendingIntent stop = PendingIntent.getService(this, 0,
        new Intent(this, AlarmPlaybackService.class).setAction(ACTION_STOP_ALL), flags);
    Intent launch = getPackageManager().getLaunchIntentForPackage(getPackageName());
    NotificationCompat.Builder builder = new NotificationCompat.Builder(this, AUDIO_CHANNEL)
        .setSmallIcon(getApplicationInfo().icon)
        .setContentTitle("Travel reminder ringing")
        .setContentText("Use Stop or Snooze on the reminder notification.")
        .setOngoing(true)
        .setSilent(true)
        .addAction(0, "Stop ringing", stop);
    if (launch != null) {
      builder.setContentIntent(PendingIntent.getActivity(this, 0, launch, flags));
    }
    return builder.build();
  }

  private static void showPlaybackError(Context context, int id) {
    try {
      NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        manager.createNotificationChannel(new NotificationChannel(
            ERROR_CHANNEL, "Alarm playback errors", NotificationManager.IMPORTANCE_HIGH));
      }
      Notification warning = new NotificationCompat.Builder(context, ERROR_CHANNEL)
          .setSmallIcon(context.getApplicationInfo().icon)
          .setContentTitle("Couldn't play reminder alarm")
          .setContentText("Check the alarm volume and app settings; set another reminder.")
          .setPriority(NotificationCompat.PRIORITY_HIGH)
          .setAutoCancel(true).build();
      manager.notify(180000 + id, warning);
    } catch (RuntimeException error) {
      Log.e(TAG, "Could not show alarm playback error", error);
    }
  }
}

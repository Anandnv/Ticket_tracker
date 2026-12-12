package com.dexterous.flutterlocalnotifications;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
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
import androidx.core.app.NotificationManagerCompat;
import androidx.core.content.ContextCompat;

import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;

/** App-specific addition: alarm playback is independent of notification sounds. */
public final class AlarmPlaybackService extends Service {
  private static final String TAG = "TravelAlarmPlayback";
  private static final String ERROR_CHANNEL = "travel_alarm_playback_errors_v1";
  private static final String ACTION_START = "travel_alarm.START";
  private static final String EXTRA_ID = "notification_id";
  private static final String EXTRA_NOTIFICATION = "notification";
  @Nullable private static AlarmPlaybackService active;
  // The plugin, receivers, and service callbacks run on the main thread.
  private static final Set<Integer> requested = new HashSet<>();

  private final Handler handler = new Handler(Looper.getMainLooper());
  private final AlarmRingTimer expirations = new AlarmRingTimer(
      new AlarmRingTimer.Scheduler() {
        @Override public void postDelayed(Runnable task, long delayMillis) {
          handler.postDelayed(task, delayMillis);
        }
        @Override public void remove(Runnable task) { handler.removeCallbacks(task); }
      }, this::expireAlarm);
  // Each distinct reminder retains its own controls. The first notification is
  // the service's foreground notification; no second playback card is created.
  private final LinkedHashMap<Integer, Notification> ringing = new LinkedHashMap<>();
  @Nullable private Integer foregroundId;
  @Nullable private MediaPlayer player;
  private int lastStartId;

  /** Called by the existing scheduler, including for snoozed alarms. */
  static void startForNotification(Context context, int id, Notification notification) {
    Intent intent = new Intent(context, AlarmPlaybackService.class)
        .setAction(ACTION_START).putExtra(EXTRA_ID, id)
        .putExtra(EXTRA_NOTIFICATION, notification);
    requested.add(id);
    try {
      ContextCompat.startForegroundService(context, intent);
    } catch (RuntimeException error) {
      requested.remove(id);
      Log.e(TAG, "Android refused to start alarm playback", error);
      makeDismissible(context, id, notification);
      showPlaybackError(context, id);
    }
  }

  /** Stop only the corresponding alarm; other reminders may still be ringing. */
  static void stopForNotification(int id) {
    requested.remove(id);
    AlarmPlaybackService service = active;
    if (service != null) service.finishAlarm(id, false);
  }

  /** Restore Stop/Snooze if Android allows the ongoing notification to be swiped. */
  static void restoreIfRinging(int id) {
    AlarmPlaybackService service = active;
    if (service == null) return;
    Notification notification = service.ringing.get(id);
    if (notification == null) return;
    try {
      NotificationManagerCompat.from(service).notify(id, notification);
    } catch (RuntimeException error) {
      Log.e(TAG, "Could not restore alarm controls", error);
    }
  }

  @Override public void onCreate() {
    super.onCreate();
    active = this;
  }

  @Override @SuppressWarnings("deprecation")
  public int onStartCommand(@Nullable Intent intent, int flags, int startId) {
    lastStartId = startId;
    if (intent == null || !ACTION_START.equals(intent.getAction()) || !intent.hasExtra(EXTRA_ID)) {
      if (ringing.isEmpty()) stopSelf(startId);
      return START_NOT_STICKY;
    }
    int id = intent.getIntExtra(EXTRA_ID, -1);
    if (!requested.contains(id)) {
      if (ringing.isEmpty()) stopSelf(startId);
      return START_NOT_STICKY;
    }
    Notification notification = intent.getParcelableExtra(EXTRA_NOTIFICATION);
    if (notification == null) {
      requested.remove(id);
      Log.e(TAG, "Alarm notification missing; cannot start foreground playback");
      showPlaybackError(this, id);
      if (ringing.isEmpty()) stopSelf(startId);
      return START_NOT_STICKY;
    }
    try {
      ringing.put(id, notification);
      // Promote only the first notification. Other simultaneous reminders keep
      // their own ongoing controls and are promoted if the first one stops.
      if (foregroundId == null) promote(id, notification);
      expirations.start(id);
      if (player == null) startAudio(id);
    } catch (Exception error) {
      Log.e(TAG, "Could not play reminder alarm", error);
      finishAlarm(id, true);
      showPlaybackError(this, id);
    }
    return START_NOT_STICKY;
  }

  private void promote(int id, Notification notification) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
      startForeground(id, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
    } else {
      startForeground(id, notification);
    }
    foregroundId = id;
  }

  private void startAudio(int id) throws Exception {
    Uri alarm = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);
    if (alarm == null) throw new IllegalStateException("No default alarm tone is configured");
    MediaPlayer candidate = new MediaPlayer();
    try {
      candidate.setAudioAttributes(new AudioAttributes.Builder()
          .setUsage(AudioAttributes.USAGE_ALARM)
          .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build());
      // The wake lock is released with the MediaPlayer at stop or timeout.
      candidate.setWakeMode(this, PowerManager.PARTIAL_WAKE_LOCK);
      candidate.setDataSource(this, alarm);
      candidate.setLooping(true);
      candidate.setOnErrorListener((ignored, what, extra) -> {
        Log.e(TAG, "Alarm playback failed: " + what + "/" + extra);
        stopAllAndKeepNotifications();
        showPlaybackError(this, id);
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

  private void expireAlarm(int id) {
    // After the one-minute limit the sound has stopped, so the remaining
    // reminder can be dismissed normally or snoozed for another occurrence.
    finishAlarm(id, true);
  }

  private void finishAlarm(int id, boolean keepNotification) {
    requested.remove(id);
    expirations.cancel(id);
    Notification ended = ringing.remove(id);
    if (foregroundId != null && foregroundId == id) {
      if (ringing.isEmpty()) {
        stopForeground(false); // Leave the reminder until handled or dismissed.
        foregroundId = null;
      } else {
        Map.Entry<Integer, Notification> next = ringing.entrySet().iterator().next();
        try {
          promote(next.getKey(), next.getValue());
        } catch (RuntimeException error) {
          Log.e(TAG, "Could not transfer foreground alarm notification", error);
          stopAllAndKeepNotifications();
          showPlaybackError(this, next.getKey());
        }
      }
    }
    if (keepNotification && ended != null) makeDismissible(this, id, ended);
    if (ringing.isEmpty()) {
      releaseAudio();
      // Do not stop a newer alarm request already queued for delivery.
      stopSelfResult(lastStartId);
    }
  }

  private void stopAllAndKeepNotifications() {
    requested.clear();
    expirations.cancelAll();
    stopForeground(false);
    foregroundId = null;
    for (Map.Entry<Integer, Notification> item : ringing.entrySet()) {
      makeDismissible(this, item.getKey(), item.getValue());
    }
    ringing.clear();
    releaseAudio();
    stopSelfResult(lastStartId);
  }

  private static void makeDismissible(Context context, int id, Notification notification) {
    notification.flags &= ~(Notification.FLAG_ONGOING_EVENT | Notification.FLAG_FOREGROUND_SERVICE);
    notification.deleteIntent = null;
    try {
      NotificationManagerCompat.from(context).notify(id, notification);
    } catch (RuntimeException error) {
      Log.e(TAG, "Could not update reminder notification", error);
    }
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
    expirations.cancelAll();
    releaseAudio();
    if (!ringing.isEmpty()) {
      // If Android ends the service unexpectedly, don't leave the remaining
      // reminder cards permanently ongoing after sound has stopped.
      stopForeground(false);
      for (Map.Entry<Integer, Notification> item : ringing.entrySet()) {
        makeDismissible(this, item.getKey(), item.getValue());
      }
      ringing.clear();
      foregroundId = null;
    }
    // A newer service start may already be queued; retain its requested ID.
    if (active == this) active = null;
    super.onDestroy();
  }

  @Nullable @Override public IBinder onBind(Intent intent) { return null; }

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

package com.dexterous.flutterlocalnotifications;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.robolectric.Shadows.shadowOf;

import android.app.Notification;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.android.controller.ServiceController;
import org.robolectric.annotation.Config;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.Map;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 28, manifest = Config.NONE)
public class AlarmDismissReceiverTest {
  @SuppressWarnings("unchecked")
  @Test public void swipeRestoresOnlyAnAlarmThatIsStillRinging() throws Exception {
    ServiceController<AlarmPlaybackService> controller =
        Robolectric.buildService(AlarmPlaybackService.class).create();
    AlarmPlaybackService service = controller.get();
    Context context = RuntimeEnvironment.getApplication();
    NotificationManager manager =
        (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
    Field field = AlarmPlaybackService.class.getDeclaredField("ringing");
    field.setAccessible(true);
    Map<Integer, Notification> ringing = (Map<Integer, Notification>) field.get(service);
    ringing.put(42, new Notification());

    AlarmDismissReceiver receiver = new AlarmDismissReceiver();
    Intent swipe = new Intent().setAction(AlarmDismissReceiver.ACTION_DISMISSED)
        .putExtra(AlarmDismissReceiver.EXTRA_ID, 42);
    receiver.onReceive(context, swipe);
    assertNotNull(shadowOf(manager).getNotification(42));

    // Once the alarm has stopped, a late swipe event must not resurrect it.
    ringing.remove(42);
    manager.cancel(42);
    receiver.onReceive(context, swipe);
    assertNull(shadowOf(manager).getNotification(42));
    controller.destroy();
  }

  @Test public void timedOutReminderBecomesDismissible() throws Exception {
    Context context = RuntimeEnvironment.getApplication();
    Notification notification = new Notification();
    notification.flags |= Notification.FLAG_ONGOING_EVENT | Notification.FLAG_FOREGROUND_SERVICE;
    notification.deleteIntent = PendingIntent.getBroadcast(context, 43,
        new Intent(context, AlarmDismissReceiver.class), PendingIntent.FLAG_IMMUTABLE);
    Method method = AlarmPlaybackService.class.getDeclaredMethod(
        "makeDismissible", Context.class, int.class, Notification.class);
    method.setAccessible(true);
    method.invoke(null, context, 43, notification);
    assertEquals(0, notification.flags &
        (Notification.FLAG_ONGOING_EVENT | Notification.FLAG_FOREGROUND_SERVICE));
    assertNull(notification.deleteIntent);
    NotificationManager manager =
        (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
    assertNotNull(shadowOf(manager).getNotification(43));
  }
}

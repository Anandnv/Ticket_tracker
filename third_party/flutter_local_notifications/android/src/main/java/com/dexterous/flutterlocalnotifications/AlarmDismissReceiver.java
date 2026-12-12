package com.dexterous.flutterlocalnotifications;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Re-post active alarm controls on devices that allow ongoing notifications to be swiped. */
public final class AlarmDismissReceiver extends BroadcastReceiver {
  static final String ACTION_DISMISSED = "travel_alarm.DISMISSED";
  static final String EXTRA_ID = "notification_id";

  @Override public void onReceive(Context context, Intent intent) {
    if (ACTION_DISMISSED.equals(intent.getAction()) && intent.hasExtra(EXTRA_ID)) {
      AlarmPlaybackService.restoreIfRinging(intent.getIntExtra(EXTRA_ID, -1));
    }
  }
}

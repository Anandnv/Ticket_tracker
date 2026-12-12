package com.dexterous.flutterlocalnotifications;

import java.util.HashMap;
import java.util.Map;

/** Tracks a separate one-minute ringing window for each active notification. */
final class AlarmRingTimer {
  static final long MAX_RING_MILLIS = 60_000L;

  interface Scheduler {
    void postDelayed(Runnable task, long delayMillis);
    void remove(Runnable task);
  }

  interface OnExpired { void run(int notificationId); }

  private final Scheduler scheduler;
  private final OnExpired onExpired;
  private final Map<Integer, Runnable> pending = new HashMap<>();

  AlarmRingTimer(Scheduler scheduler, OnExpired onExpired) {
    this.scheduler = scheduler;
    this.onExpired = onExpired;
  }

  void start(final int id) {
    cancel(id);
    Runnable task = new Runnable() {
      @Override public void run() {
        if (pending.get(id) != this) return;
        onExpired.run(id);
      }
    };
    pending.put(id, task);
    scheduler.postDelayed(task, MAX_RING_MILLIS);
  }

  void cancel(int id) {
    Runnable old = pending.remove(id);
    if (old != null) scheduler.remove(old);
  }

  void cancelAll() {
    for (Runnable task : pending.values()) scheduler.remove(task);
    pending.clear();
  }

  boolean isEmpty() { return pending.isEmpty(); }
}

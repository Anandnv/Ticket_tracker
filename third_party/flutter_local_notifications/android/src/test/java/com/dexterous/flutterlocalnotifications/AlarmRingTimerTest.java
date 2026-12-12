package com.dexterous.flutterlocalnotifications;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public class AlarmRingTimerTest {
  private static final class FakeScheduler implements AlarmRingTimer.Scheduler {
    final Map<Runnable, Long> tasks = new LinkedHashMap<>();
    @Override public void postDelayed(Runnable task, long delay) { tasks.put(task, delay); }
    @Override public void remove(Runnable task) { tasks.remove(task); }
    void fire(Runnable task) { if (tasks.remove(task) != null) task.run(); }
  }

  @Test public void expiresAfterOneMinuteAndKeepsOtherAlarmActive() {
    FakeScheduler scheduler = new FakeScheduler();
    List<Integer> expired = new ArrayList<>();
    AlarmRingTimer[] timer = new AlarmRingTimer[1];
    timer[0] = new AlarmRingTimer(scheduler, id -> {
      expired.add(id);
      timer[0].cancel(id);
    });
    timer[0].start(1);
    timer[0].start(2);
    assertEquals(2, scheduler.tasks.size());
    assertTrue(scheduler.tasks.values().stream().allMatch(delay -> delay == 60_000L));
    scheduler.fire(scheduler.tasks.keySet().iterator().next());
    assertEquals(java.util.Collections.singletonList(1), expired);
    assertFalse(timer[0].isEmpty());
    timer[0].cancel(2);
    assertTrue(timer[0].isEmpty());
    assertTrue(scheduler.tasks.isEmpty());
  }

  @Test public void restartingOrCancellingPreventsOldExpiry() {
    FakeScheduler scheduler = new FakeScheduler();
    List<Integer> expired = new ArrayList<>();
    AlarmRingTimer timer = new AlarmRingTimer(scheduler, expired::add);
    timer.start(4);
    Runnable old = scheduler.tasks.keySet().iterator().next();
    timer.start(4);
    old.run(); // A stale callback cannot stop the replacement alarm.
    assertTrue(expired.isEmpty());
    timer.cancelAll();
    assertTrue(timer.isEmpty());
    assertTrue(scheduler.tasks.isEmpty());
  }
}

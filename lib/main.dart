import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'models.dart';
import 'notification_service.dart';
import 'plan_import_choice_dialog.dart';
import 'plan_import_dialog.dart';
import 'plan_import_policy.dart';
import 'plan_parser.dart';
import 'route_planner.dart';
import 'storage.dart';
import 'supabase_config.dart';
import 'supabase_sync.dart';
import 'travel_ai.dart';
import 'travel_ai_supabase.dart';
import 'travel_engine.dart';
import 'travel_plan_panel.dart';
import 'travel_repository.dart';
import 'travel_resolution.dart';
import 'travel_validation.dart';
import 'visit_editor_dialog.dart';

export 'models.dart';
export 'plan_parser.dart';
export 'route_planner.dart';
export 'storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Supabase is optional at runtime: if init fails, the app still works locally.
  try {
    await SupabaseSyncService.initialize();
  } catch (e) {
    debugPrint('Supabase init failed: $e');
  }

  // Notifications are best-effort; permission is requested from the UI.
  try {
    await NotificationService.instance.initialize();
  } catch (e) {
    debugPrint('Notification init failed: $e');
  }

  runApp(const KarunyaTravelApp());
}

// ── App shell ────────────────────────────────────────────────────────────────

class KarunyaTravelApp extends StatelessWidget {
  const KarunyaTravelApp({super.key, this.aiClient, this.aliasRepository, this.reviewCache});
  final TravelAiClient? aiClient;
  final TravelAliasRepository? aliasRepository;
  final AiReviewCache? reviewCache;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Karunya Camp Travel Desk',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xff0d8178),
            brightness: Brightness.light,
          ),
          scaffoldBackgroundColor: const Color(0xfff5f7f8),
          cardTheme: CardThemeData(
            color: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xfff5f7f8),
            surfaceTintColor: Colors.transparent,
          ),
        ),
        home: TravelHome(aiClient: aiClient, aliasRepository: aliasRepository, reviewCache: reviewCache),
      );
}

class TravelHome extends StatefulWidget {
  const TravelHome({super.key, this.aiClient, this.aliasRepository, this.reviewCache});
  final TravelAiClient? aiClient;
  final TravelAliasRepository? aliasRepository;
  final AiReviewCache? reviewCache;

  @override
  State<TravelHome> createState() => _TravelHomeState();
}

class _TravelHomeState extends State<TravelHome> {
  final AppStorage _storage = AppStorage();
  final SupabaseSyncService _sync = SupabaseSyncService();
  late final TravelAiClient _aiClient = widget.aiClient ?? SupabaseTravelAiClient(() => _sync.authenticatedClient);
  late final TravelAliasRepository _aliasRepository = widget.aliasRepository ?? TravelAliasRepository(clientProvider: () => _sync.authenticatedClient);
  late final AiReviewService _aiReviews = AiReviewService(client: _aiClient, cache: widget.reviewCache ?? WorkspaceReviewCache(local: PreferencesReviewCache(), clientProvider: () => _sync.authenticatedClient));
  List<DoctorRecord> _doctors = defaultDoctors;
  List<LocationAlias> _locationAliases = const [];
  List<DoctorAlias> _doctorAliases = const [];
  TravelPlan _travelPlan = const TravelPlan(campaigns: [], excluded: [], journeys: [], groups: []);
  TravelValidation _travelValidation = const TravelValidation(issues: [], campaignsIncluded: 0, doctors: 0, travelEntries: 0, missingJourneys: 0, duplicateJourneys: 0, schedulingConflicts: 0, unresolvedLocations: 0);
  AiReviewResult? _aiResult;
  bool _aiBusy = false;
  bool _aiPending = false;
  bool _autoAiReview = true;
  String? _planFingerprint;

  int _tab = 0;
  List<CampVisit> _visits = [];
  Map<String, bool> _booked = {};
  Map<String, String> _dateOverrides = {};
  bool _loading = true;
  bool _clearingPlan = false;
  bool _pendingOnly = false;
  String _doctorFilter = 'All';
  String? _loadError;
  String? _rawCorruptBackup;

  // Sync state
  bool _syncing = false;
  String _syncStatus = 'Local only';
  DateTime? _lastSyncedAt;
  bool _applyingRemote = false;

  // Reminder state
  ReminderSettings _reminderSettings = const ReminderSettings(enabled: false, hour: 9, minute: 0);
  bool _notificationPermissionGranted = false;
  Map<String, TicketReminder> _ticketReminders = {};

  List<TicketLeg> get _legs => buildTicketLegs(_visits, locations: LocationResolver(aliases: _locationAliases));
  int get _pendingCount => _legs.where((t) => !(_booked[t.id] ?? false)).length;
  int get _bookedCount => _legs.length - _pendingCount;

  List<String> get _doctorNames {
    final names = _visits.map((v) => v.doctor).toSet().toList()..sort();
    return names;
  }

  bool get _isSignedIn => _sync.isReady && _sync.isSignedIn;
  String? get _signedInEmail => _sync.currentUser?.email;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _sync.unsubscribe();
    super.dispose();
  }

  Future<void> _load() async {
    final result = await _storage.load();
    if (!mounted) return;
    setState(() {
      _visits = [...result.state.visits]..sort(_compareVisits);
      _booked = {...result.state.booked};
      _dateOverrides = {...result.state.dateOverrides};
      _loading = false;

      if (result.status == LoadStatus.corrupt) {
        _loadError = result.error;
        _rawCorruptBackup = result.rawBackup;
      }
    });
    _refreshTravelPlan(autoAi: false);

    await _initAfterLoad();
  }

  Future<void> _loadAliases({bool autoAi = false}) async {
    try {
      final snapshot = await _aliasRepository.load(visits: _visits);
      if (!mounted) return;
      setState(() {
        _doctors = snapshot.doctors;
        _locationAliases = snapshot.locationAliases;
        _doctorAliases = snapshot.doctorAliases;
      });
      final bookedBefore = _booked.length;
      final overridesBefore = _dateOverrides.length;
      setState(_reconcileAfterVisitChange);
      if (bookedBefore != _booked.length || overridesBefore != _dateOverrides.length) await _storage.save(_state);
      _refreshTravelPlan(autoAi: autoAi);
    } catch (_) { /* Local workflow remains available. */ }
  }

  void _refreshTravelPlan({bool autoAi = false}) {
    final plan = TravelEngine(locations: LocationResolver(aliases: _locationAliases)).generate(_visits, dateOverrides: _dateOverrides);
    final validation = const TravelValidator().validate(plan, dateOverrides: _dateOverrides);
    final fingerprint = reviewFingerprint(plan, validation);
    final changed = fingerprint != _planFingerprint;
    if (!mounted) return;
    setState(() {
      _travelPlan = plan;
      _travelValidation = validation;
      if (changed) { _planFingerprint = fingerprint; _aiResult = null; }
    });
    if (changed && autoAi && _autoAiReview && _visits.isNotEmpty) {
      if (_aiBusy) { _aiPending = true; } else { _verifyWithAi(); }
    }
  }

  Future<void> _verifyWithAi({bool manual = false}) async {
    if (_aiBusy || _visits.isEmpty) return;
    setState(() => _aiBusy = true);
    final plan = _travelPlan;
    final validation = _travelValidation;
    final fingerprint = reviewFingerprint(plan, validation);
    final result = await _aiReviews.review(plan, validation, forceRefresh: manual);
    if (!mounted) return;
    final latest = fingerprint == _planFingerprint;
    setState(() {
      if (latest) {
        _aiResult = result;
      }
      _aiBusy = false;
    });
    if (!latest && _autoAiReview && _visits.isNotEmpty) { _aiPending = false; _verifyWithAi(); }
    else if (_aiPending) { _aiPending = false; }
  }

  void _retryAiAfterSignIn() {
    if (!mounted || !_aiClient.isAvailable || _visits.isEmpty ||
        (_aiResult?.reason != AiUnavailableReason.signIn && _aiResult?.reason != AiUnavailableReason.sessionExpired)) {
      return;
    }
    if (_autoAiReview) {
      _verifyWithAi();
    } else {
      setState(() => _aiResult = null);
    }
  }

  Future<void> _generateTravelPlan() async {
    _refreshTravelPlan(autoAi: false);
    setState(() => _tab = 3);
    if (_autoAiReview && _visits.isNotEmpty &&
        (_aiResult == null || (_aiResult?.status == 'unavailable' && _aiClient.isAvailable))) {
      await _verifyWithAi();
    }
  }

  Future<void> _regenerateTravelPlan() async {
    _refreshTravelPlan(autoAi: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Travel plan regenerated and validated.')));
  }

  Future<void> _applyCorrections() async {
    final corrected = applyVerifiedCorrections(_visits, _travelPlan, dateOverrides: _dateOverrides, engine: TravelEngine(locations: LocationResolver(aliases: _locationAliases)));
    setState(() { _travelPlan = corrected.plan; _travelValidation = corrected.validation; });
    _refreshTravelPlan(autoAi: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(corrected.corrections == 0 ? 'No deterministic corrections were needed.' : 'Applied ${corrected.corrections} verified correction(s); validation rerun.')));
  }

  Future<void> _requestStartupPermissions() async {
    try {
      final granted = await NotificationService.instance.requestPermissionIfFirstLaunch();
      if (!mounted) return;
      setState(() => _notificationPermissionGranted = granted);
      // Request exact-alarm permission for time-based reminders (Android 12+).
      await NotificationService.instance.requestExactAlarmPermission();
    } catch (_) {
      // Best-effort; app continues without notification permission.
    }
  }

  Future<void> _initAfterLoad() async {
    await _requestStartupPermissions();
    await _loadReminderSettings();
    await _loadAliases();

    if (_sync.isReady) {
      _syncStatus = _isSignedIn ? 'Signed in' : 'Not signed in';
      // Listen for auth changes.
      _sync.authStateChanges?.listen((_) {
        if (!mounted) return;
        setState(() {
          _syncStatus = _isSignedIn ? 'Signed in' : 'Not signed in';
        });
        if (_isSignedIn) {
          _loadAliases();
          _pullRemote(showFeedback: false);
          _subscribeRealtime();
          _retryAiAfterSignIn();
        } else {
          _sync.unsubscribe();
        }
      });

      if (_isSignedIn) {
        await _loadAliases();
        await _pullRemote(showFeedback: false);
        _subscribeRealtime();
      }
    } else {
      _syncStatus = SupabaseConfig.isConfigured
          ? 'Cloud sync unavailable'
          : 'Cloud sync not configured';
    }

    if (_loadError == null) {
      await _refreshReminderSchedule();
      await _refreshTicketReminders();
    }
    if (mounted) setState(() {});
  }

  void _subscribeRealtime() {
    _sync.subscribe((remote) async {
      if (!mounted || _applyingRemote || _syncing || _loadError != null) return;
      if (decideRemotePlan(remote, _state) == RemotePlanDecision.confirmEmptyShared) {
        // Re-fetch before asking: the realtime event may already be stale.
        await _pullRemote(showFeedback: false);
        return;
      }
      _applyingRemote = true;
      try {
        setState(() {
          _visits = [...remote.visits]..sort(_compareVisits);
          _booked = {...remote.booked};
          _dateOverrides = {...remote.dateOverrides};

          _lastSyncedAt = DateTime.now();
          _syncStatus = 'Synced';
        });
        await _storage.save(_state);
        await _refreshReminderSchedule();
        await _refreshTicketReminders();
        _refreshTravelPlan(autoAi: true);
      } finally {
        _applyingRemote = false;
      }
    });
  }

  AppState get _state => AppState(
        visits: _visits,
        booked: _booked,
        dateOverrides: _dateOverrides,
      );

  Future<void> _save() async {
    await _storage.save(_state);
    _refreshTravelPlan(autoAi: true);
    await _refreshReminderSchedule();
    await _refreshTicketReminders();
    if (_isSignedIn && !_applyingRemote) {
      await _pushRemote(showFeedback: false);
    }
  }

  int _compareVisits(CampVisit a, CampVisit b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    final byCity = a.placeLabel.compareTo(b.placeLabel);
    if (byCity != 0) return byCity;
    return a.doctor.compareTo(b.doctor);
  }

  DateTime _dateFor(TicketLeg leg) {
    final raw = _dateOverrides[leg.id];
    if (raw == null) return leg.suggestedDate;
    final parsed = parseCalendarDate(raw);
    return parsed ?? leg.suggestedDate;
  }

  Future<void> _pullRemote({bool showFeedback = true}) async {
    if (!_isSignedIn || _syncing) return;
    if (_loadError != null) {
      if (showFeedback && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Recover or back up unreadable local data before syncing.')),
        );
      }
      return;
    }
    setState(() => _syncing = true);
    final result = await _sync.fetchWorkspaceState();
    if (!mounted) return;

    if (!result.ok) {
      setState(() {
        _syncing = false;
        _syncStatus = 'Sync error';
      });
      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.message ?? 'Could not sync.')),
        );
      }
      return;
    }

    final remote = result.state;
    final decision = decideRemotePlan(remote, _state);
    if (decision == RemotePlanDecision.noSharedState) {
      // Only a missing row is uninitialized. A saved empty row may be an
      // intentional reset and must never be silently replaced by old data.
      final hasLocalData = _visits.isNotEmpty || _booked.isNotEmpty || _dateOverrides.isNotEmpty;
      final push = hasLocalData ? await _sync.pushWorkspaceState(_state) : null;
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncStatus = push == null ? 'Signed in' : (push.ok ? 'Synced' : 'Sync error');
        if (push?.ok == true) _lastSyncedAt = DateTime.now();
      });
      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(push == null
              ? 'No shared plan found yet. Local plan kept.'
              : (push.ok ? 'Local plan saved to the shared workspace.' : (push.message ?? 'Sync failed.'))),
        ));
      }
      return;
    }

    if (decision == RemotePlanDecision.confirmEmptyShared) {
      final useShared = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Shared plan is empty'),
          content: const Text(
            'The shared workspace is empty, but this device has a local plan. '
            'Using the shared plan will remove local visits and ticket status. '
            'Keeping the local plan does not restore it to the cloud now; a later '
            'local edit may replace the shared plan. Copy a backup first if needed.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Keep local plan')),
            FilledButton.tonal(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Use empty shared plan')),
          ],
        ),
      );
      if (!mounted) return;
      if (useShared != true) {
        setState(() {
          _syncing = false;
          _syncStatus = 'Local plan kept (not synced)';
        });
        return;
      }
    }

    // The no-shared-state branch has already returned.
    final shared = remote!;
    _applyingRemote = true;
    try {
      setState(() {
        _visits = [...shared.visits]..sort(_compareVisits);
        _booked = {...shared.booked};
        _dateOverrides = {...shared.dateOverrides};

        _syncing = false;
        _syncStatus = 'Synced';
        _lastSyncedAt = DateTime.now();
      });
      await _storage.save(_state);
      await _refreshReminderSchedule();
      await _refreshTicketReminders();
      _refreshTravelPlan(autoAi: true);
    } finally {
      _applyingRemote = false;
    }

    if (showFeedback && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Synced from cloud.')),
      );
    }
  }

  Future<void> _pushRemote({bool showFeedback = true}) async {
    if (!_isSignedIn) {
      if (showFeedback && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sign in to sync with the cloud.')),
        );
      }
      return;
    }
    setState(() => _syncing = true);
    final result = await _sync.pushWorkspaceState(_state);
    if (!mounted) return;
    setState(() {
      _syncing = false;
      _syncStatus = result.ok ? 'Synced' : 'Sync error';
      if (result.ok) _lastSyncedAt = DateTime.now();
    });
    if (showFeedback) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.ok ? 'Synced to cloud.' : (result.message ?? 'Sync failed.'))),
      );
    }
  }

  Future<void> _signInDialog() async {
    if (!_sync.isReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Supabase is not configured in this build.')),
      );
      return;
    }

    final emailController = TextEditingController();
    final passwordController = TextEditingController();
    var isSignUp = false;
    var busy = false;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isSignUp ? 'Create staff account' : 'Sign in for sync'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sign in to share the tour plan and ticket status across manager/staff devices.',
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passwordController,
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!, style: const TextStyle(color: Color(0xffb42318), fontSize: 12)),
                ],
                const SizedBox(height: 8),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setDialogState(() {
                            isSignUp = !isSignUp;
                            error = null;
                          }),
                  child: Text(isSignUp ? 'Already have an account? Sign in' : 'Need an account? Create one'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final email = emailController.text.trim();
                      final password = passwordController.text;
                      if (email.isEmpty || password.isEmpty) {
                        setDialogState(() => error = 'Enter email and password.');
                        return;
                      }
                      setDialogState(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        if (isSignUp) {
                          final res = await _sync.signUp(email: email, password: password);
                          if (res.session == null && res.user != null) {
                            // Email confirmation may be required depending on project settings.
                            setDialogState(() {
                              busy = false;
                              error = 'Account created. Check your email to confirm, then sign in.';
                            });
                            return;
                          }
                        } else {
                          await _sync.signIn(email: email, password: password);
                        }
                        if (!dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        _retryAiAfterSignIn();
                      } catch (e) {
                        setDialogState(() {
                          busy = false;
                          error = e.toString();
                        });
                      }
                    },
              child: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(isSignUp ? 'Create account' : 'Sign in'),
            ),
          ],
        ),
      ),
    );

    emailController.dispose();
    passwordController.dispose();

    if (!mounted) return;
    if (_isSignedIn) {
      setState(() => _syncStatus = 'Signed in');
      await _loadAliases();
      await _pullRemote(showFeedback: false);
      _subscribeRealtime();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Signed in as ${_signedInEmail ?? 'staff user'}.')),
      );
    }
  }

  Future<void> _signOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Cloud sync will stop on this device. The local copy of the plan will remain on this device.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (confirm != true) return;
    await _sync.signOut();
    if (!mounted) return;
    setState(() => _syncStatus = 'Signed out');
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Signed out.')),
    );
  }

  Future<void> _loadReminderSettings() async {
    try {
      final settings = await NotificationService.instance.loadSettings();
      final enabled = await NotificationService.instance.areNotificationsEnabled();
      final ticketReminders = await NotificationService.instance.loadTicketReminders();
      if (!mounted) return;
      setState(() {
        _reminderSettings = settings;
        _notificationPermissionGranted = enabled;
        _ticketReminders = ticketReminders;
      });
    } catch (_) {
      // Keep defaults.
    }
  }

  Future<void> _refreshReminderSchedule() async {
    try {
      await NotificationService.instance.scheduleDailyReminder(
        settings: _reminderSettings,
        pendingCount: _pendingCount,
      );
    } catch (error) {
      // Keep the app usable, but leave evidence for release-build diagnosis.
      debugPrint('Daily reminder refresh failed: $error');
    }
  }

  Future<bool> _refreshTicketReminders() async {
    try {
      final validIds = _legs.map((l) => l.id).toSet();
      for (final leg in _legs) {
        final reminder = _ticketReminders[leg.id];
        if (reminder == null) continue;
        final booked = _booked[leg.id] ?? false;
        if (booked || !reminder.enabled) {
          await NotificationService.instance.cancelTicketReminder(leg.id);
          continue;
        }
        await NotificationService.instance.scheduleTicketReminder(
          legId: leg.id,
          doctorName: doctorDisplay(leg.doctor),
          route: '${leg.from} → ${leg.to}',
          travelDate: _dateFor(leg),
          reminder: reminder,
        );
      }
      // Cancel and prune reminders for legs that no longer exist.
      final staleIds = _ticketReminders.keys.where((id) => !validIds.contains(id)).toList();
      if (staleIds.isNotEmpty) {
        for (final id in staleIds) {
          await NotificationService.instance.cancelTicketReminder(id, strict: true);
        }
        final next = Map<String, TicketReminder>.from(_ticketReminders);
        for (final id in staleIds) {
          next.remove(id);
        }
        await NotificationService.instance.saveTicketReminders(next);
        if (mounted) {
          setState(() => _ticketReminders = next);
        } else {
          _ticketReminders = next;
        }
      }
      return true;
    } catch (error) {
      debugPrint('Ticket reminder refresh failed: $error');
      return false;
    }
  }

  Future<void> _toggleReminders(bool enabled) async {
    if (enabled) {
      final granted = await NotificationService.instance.requestPermission();
      if (!mounted) return;
      setState(() => _notificationPermissionGranted = granted);
      if (!granted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Notification permission was not granted. Enable it in Android settings.')),
        );
        // Still save the preference so it activates once permission is granted.
      }
      // Needed for time-based reminders to fire reliably.
      await NotificationService.instance.requestExactAlarmPermission();
    }

    final next = _reminderSettings.copyWith(enabled: enabled);
    setState(() => _reminderSettings = next);
    await NotificationService.instance.saveSettings(next);
    await _refreshReminderSchedule();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          enabled
              ? 'Daily reminder ${_notificationPermissionGranted ? 'scheduled' : 'saved'} for ${next.timeLabel}.'
              : 'Daily reminders turned off.',
        ),
      ),
    );
  }

  Future<void> _pickReminderTime() async {
    final initial = TimeOfDay(hour: _reminderSettings.hour, minute: _reminderSettings.minute);
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: 'Daily reminder time',
    );
    if (picked == null) return;
    final next = _reminderSettings.copyWith(hour: picked.hour, minute: picked.minute);
    setState(() => _reminderSettings = next);
    await NotificationService.instance.saveSettings(next);
    await NotificationService.instance.cancelDailyReminder();
    await _refreshReminderSchedule();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Reminder time set to ${next.timeLabel}.')),
    );
  }

  Future<void> _sendTestNotification() async {
    final granted = await NotificationService.instance.requestPermission();
    if (!mounted) return;
    setState(() => _notificationPermissionGranted = granted);
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notification permission is required. Enable it in Android settings.')),
      );
      return;
    }
    await NotificationService.instance.showNow(pendingCount: _pendingCount);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Test alarm sent. Use Stop or Snooze in the notification.')),
    );
  }

  Future<void> _editTicketReminder(TicketLeg leg) async {
    final existing = _ticketReminders[leg.id];
    final travelDate = _dateFor(leg);
    final defaultAt = DateTime(
      travelDate.year,
      travelDate.month,
      travelDate.day,
      9,
      0,
    );
    var selectedDate = DateTime(
      (existing?.scheduledAt ?? defaultAt).year,
      (existing?.scheduledAt ?? defaultAt).month,
      (existing?.scheduledAt ?? defaultAt).day,
    );
    var selectedTime = TimeOfDay(
      hour: (existing?.scheduledAt ?? defaultAt).hour,
      minute: (existing?.scheduledAt ?? defaultAt).minute,
    );

    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Ticket reminder'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${doctorDisplay(leg.doctor)}  •  ${leg.from} → ${leg.to}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Travel date: ${DateFormat('EEE, d MMM yyyy').format(travelDate)}',
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700),
                ),
                const SizedBox(height: 14),
                Text(
                  'Set a notification/reminder for this ticket.',
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: dialogContext,
                      initialDate: selectedDate,
                      firstDate: DateTime(2024),
                      lastDate: DateTime(2035),
                      helpText: 'Reminder date',
                    );
                    if (picked != null) {
                      setDialogState(() => selectedDate = DateTime(picked.year, picked.month, picked.day));
                    }
                  },
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(DateFormat('EEE, d MMM yyyy').format(selectedDate)),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showTimePicker(
                      context: dialogContext,
                      initialTime: selectedTime,
                      helpText: 'Reminder time',
                    );
                    if (picked != null) {
                      setDialogState(() => selectedTime = picked);
                    }
                  },
                  icon: const Icon(Icons.schedule),
                  label: Text(selectedTime.format(context)),
                ),
                if (existing?.enabled == true) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Current reminder: ${DateFormat('EEE, d MMM yyyy · h:mm a').format(existing!.scheduledAt)}',
                    style: const TextStyle(fontSize: 11, color: Color(0xff0d6f67)),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, 'remove'),
                child: const Text('Remove reminder'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'cancel'),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(dialogContext, 'save'),
              icon: const Icon(Icons.alarm),
              label: const Text('Save reminder'),
            ),
          ],
        ),
      ),
    );

    if (action == null || action == 'cancel' || !mounted) return;

    if (action == 'remove') {
      final next = Map<String, TicketReminder>.from(_ticketReminders)..remove(leg.id);
      setState(() => _ticketReminders = next);
      await NotificationService.instance.cancelTicketReminder(leg.id);
      await NotificationService.instance.saveTicketReminders(_ticketReminders);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ticket reminder removed.')),
      );
      return;
    }

    // Save
    final granted = await NotificationService.instance.requestPermission();
    if (!mounted) return;
    setState(() => _notificationPermissionGranted = granted);
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notification permission is required for ticket reminders.')),
      );
      // Still save the reminder so it can be scheduled later if permission is granted.
    }
    await NotificationService.instance.requestExactAlarmPermission();

    final scheduledAt = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
      selectedTime.hour,
      selectedTime.minute,
    );
    final reminder = TicketReminder(enabled: true, scheduledAt: scheduledAt);
    final next = Map<String, TicketReminder>.from(_ticketReminders)..[leg.id] = reminder;
    setState(() => _ticketReminders = next);
    await NotificationService.instance.saveTicketReminders(_ticketReminders);
    await NotificationService.instance.cancelTicketReminder(leg.id);
    await NotificationService.instance.scheduleTicketReminder(
      legId: leg.id,
      doctorName: doctorDisplay(leg.doctor),
      route: '${leg.from} → ${leg.to}',
      travelDate: travelDate,
      reminder: reminder,
    );

    if (!mounted) return;
    final when = DateFormat('EEE, d MMM yyyy · h:mm a').format(scheduledAt);
    final isPast = scheduledAt.isBefore(DateTime.now());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isPast
              ? 'Reminder saved for $when, but that time is in the past so it will not ring.'
              : 'Reminder set for $when.',
        ),
      ),
    );
  }
  Future<void> _setBooked(TicketLeg leg, bool value) async {
    setState(() => _booked[leg.id] = value);
    await _save();
  }

  Future<void> _changeDate(TicketLeg leg) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dateFor(leg),
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
      helpText: 'Set train travel date',
    );
    if (picked == null) return;
    setState(() => _dateOverrides[leg.id] = dateKey(dateOnly(picked)));
    await _save();
  }

  Future<void> _editVisit({int? index, CampVisit? initial}) async {
    DoctorAlias? confirmedAlias;
    final result = await showDialog<CampVisit>(
      context: context,
      builder: (_) => VisitEditorDialog(initial: initial, doctors: _doctors, doctorAliases: _doctorAliases, locationAliases: _locationAliases, onDoctorAlias: (alias) => confirmedAlias = alias),
    );

    if (result == null || !mounted) return;

    var mappingsChanged = false;
    if (result.doctorId != null) {
      final known = _doctors.where((d) => d.id == result.doctorId).firstOrNull;
      if (known == null || doctorKey(known.name) != doctorKey(result.doctor)) {
        await _aliasRepository.saveDoctor(DoctorRecord(id: result.doctorId!, name: result.doctor));
        mappingsChanged = true;
      }
    }
    if (confirmedAlias != null) {
      await _aliasRepository.saveDoctorAlias(confirmedAlias!);
      mappingsChanged = true;
    }
    final originalLocation = initial?.originalLocation;
    if (initial?.isCampaignRoute == true && originalLocation != null) {
      final code = result.stationCode ?? (result.isManualRoute ? null : result.city.station);
      final station = stationByCode(code);
      if (station != null && !isDubai(originalLocation) && locationKey(originalLocation) != locationKey(station.name)) {
        await _aliasRepository.saveLocation(LocationAlias(alias: originalLocation, location: station.name, stationCode: station.code, status: CampaignLocationStatus.verified));
        mappingsChanged = true;
      }
    }
    if (mappingsChanged) await _loadAliases();
    if (!mounted) return;
    setState(() {
      final next = [..._visits];
      if (index != null && index >= 0 && index < next.length) {
        next.removeAt(index);
      }
      // If an identical visit already exists, replace it with the new one.
      next.removeWhere((v) => v.sameVisit(result));
      next.add(result);
      _visits = next..sort(_compareVisits);
      _reconcileAfterVisitChange();
    });
    await _save();
  }

  void _reconcileAfterVisitChange() {
    final nextLegs = buildTicketLegs(_visits, locations: LocationResolver(aliases: _locationAliases));
    final result = reconcileState(
      newLegs: nextLegs,
      previousBooked: _booked,
      previousDateOverrides: _dateOverrides,
    );
    _booked = result.booked;
    _dateOverrides = result.dateOverrides;
  }

  Future<void> _deleteVisit(CampVisit visit) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove visit?'),
        content: Text(
          'Remove ${doctorDisplay(visit.doctor)} from the ${visit.placeLabel} camp on ${DateFormat('d MMM yyyy').format(visit.date)}? Tickets will be recalculated and related booking marks may be removed if the ticket no longer exists.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep visit'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (remove != true) return;
    setState(() {
      _visits.remove(visit);
      _reconcileAfterVisitChange();
    });
    await _save();
  }

  Future<void> _importPlan() async {
    final parsed = await showDialog<PlanParseResult>(
      context: context,
      builder: (_) => PlanImportDialog(aiClient: _aiClient, doctors: _doctors, locationAliases: _locationAliases, doctorAliases: _doctorAliases),
    );
    if (parsed == null || !mounted) return;

    while (mounted) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: const ValueKey('plan-import-review'),
          title: Text('Review ${parsed.visits.length} doctor visits'),
          content: SizedBox(
            width: 520,
            height: 420,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (parsed.monthLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      parsed.monthLabel!,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                if (parsed.warnings.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xfffff5e5),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xfff2d8a7)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Warnings (${parsed.warnings.length})',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xff8a4b00),
                          ),
                        ),
                        const SizedBox(height: 4),
                        for (final w in parsed.warnings.take(6))
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '• $w',
                              style: const TextStyle(fontSize: 11, color: Color(0xff7a4a12)),
                            ),
                          ),
                        if (parsed.warnings.length > 6)
                          Text(
                            '• …and ${parsed.warnings.length - 6} more.',
                            style: const TextStyle(fontSize: 11, color: Color(0xff7a4a12)),
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView.separated(
                    itemCount: parsed.visits.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final v = parsed.visits[i];
                      return ListTile(
                        dense: true,
                        title: Text('${doctorDisplay(v.doctor)} · ${v.placeLabel}'),
                        subtitle: Text(DateFormat('EEE, d MMM yyyy').format(v.date)),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Nothing changes yet. If you have existing visits, you will choose whether to keep or replace them next. Booking marks and edited ticket dates stay for tickets that still exist.',
                  style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade700),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Go back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Use this plan'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;

      final existing = [..._visits];
      final booked = {..._booked};
      final overrides = {..._dateOverrides};
      final currentAliases = [..._locationAliases];
      final effectiveAliases = mergePlanImportLocationAliases(currentAliases, parsed.locationAliases);
      final locations = LocationResolver(aliases: effectiveAliases);
      PlanImportPreview preview(PlanImportMode mode) => previewPlanImport(
        existing: existing,
        incoming: parsed.visits,
        mode: mode,
        booked: booked,
        dateOverrides: overrides,
        locations: locations,
      );
      final keep = preview(PlanImportMode.keepExisting);
      PlanImportMode mode;
      PlanImportPreview selected;
      if (existing.isEmpty) {
        mode = PlanImportMode.keepExisting;
        selected = keep;
      } else {
        final replace = preview(PlanImportMode.replaceAll);
        final decision = await showDialog<PlanImportDecision>(
          context: context,
          builder: (_) => PlanImportChoiceDialog(
            existingCount: existing.length,
            importedCount: parsed.visits.length,
            keepPreview: keep,
            replacePreview: replace,
          ),
        );
        if (!mounted || decision == null) return;
        if (decision.goBack) continue;
        final choice = decision.mode;
        if (choice == null) return;
        mode = choice;
        selected = mode == PlanImportMode.keepExisting ? keep : replace;
      }

      // Remote sync or alias loading may have changed the data while a dialog
      // was open. Reopen the review rather than apply a stale preview.
      if (!_sameImportVisits(existing, _visits) || !mapEquals(booked, _booked) ||
          !mapEquals(overrides, _dateOverrides) || !_sameImportAliases(currentAliases, _locationAliases)) {
        continue;
      }

      final doctorsToSave = parsed.doctors.where((d) => !_doctors.any((known) => known.id == d.id && doctorKey(known.name) == doctorKey(d.name))).toList();
      final locationAliases = [...parsed.locationAliases];
      final doctorAliases = [...parsed.doctorAliases];
      setState(() {
        _visits = [...selected.visits]..sort(_compareVisits);
        _booked = selected.reconciliation.booked;
        _dateOverrides = selected.reconciliation.dateOverrides;
        _locationAliases = effectiveAliases;
        _doctorAliases = mergePlanImportDoctorAliases(_doctorAliases, doctorAliases);
        _doctors = mergeDoctorRecords([..._doctors, ...parsed.doctors], parsed.visits);
        _tab = 0;
        _doctorFilter = 'All';
      });
      _refreshTravelPlan(autoAi: true);
      await _save();
      if (!mounted) return;
      await Future.wait(doctorsToSave.map(_aliasRepository.saveDoctor));
      await Future.wait([
        ...locationAliases.map(_aliasRepository.saveLocation),
        ...doctorAliases.map(_aliasRepository.saveDoctorAlias),
      ]);
      if (!mounted) return;
      final kept = selected.reconciliation.keptBooked;
      final dropped = selected.reconciliation.droppedBooked;
      final added = mode == PlanImportMode.keepExisting && existing.isNotEmpty
          ? ' Added ${selected.addedCount} new visit${selected.addedCount == 1 ? '' : 's'}.'
          : '';
      final msg = dropped > 0
          ? 'Plan imported.$added Kept $kept booked ticket${kept == 1 ? '' : 's'}; removed $dropped that no longer match.'
          : 'Plan imported.$added Kept $kept booked ticket${kept == 1 ? '' : 's'}.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      return;
    }
  }

  bool _sameImportVisits(List<CampVisit> previous, List<CampVisit> current) {
    if (previous.length != current.length) return false;
    for (var i = 0; i < previous.length; i++) {
      if (!identical(previous[i], current[i])) return false;
    }
    return true;
  }

  bool _sameImportAliases(List<LocationAlias> previous, List<LocationAlias> current) {
    final previousValues = {for (final a in previous) locationKey(a.alias): (a.location, a.stationCode, a.status)};
    final currentValues = {for (final a in current) locationKey(a.alias): (a.location, a.stationCode, a.status)};
    return mapEquals(previousValues, currentValues);
  }

  Future<void> _copyPendingTickets() async {
    final pending = _legs.where((t) => !(_booked[t.id] ?? false)).toList();
    final buffer = StringBuffer();
    final monthLabel = _visits.isEmpty
        ? 'No plan loaded'
        : DateFormat('MMMM yyyy').format(_visits.first.date);
    buffer.writeln('Karunya Camp Travel — Pending tickets');
    buffer.writeln(monthLabel);
    buffer.writeln('Generated: ${DateFormat('d MMM yyyy, h:mm a').format(DateTime.now())}');
    buffer.writeln('Pending: ${pending.length} / ${_legs.length}');
    buffer.writeln('');

    if (_legs.isEmpty) {
      buffer.writeln('No tickets yet.');
    } else if (pending.isEmpty) {
      buffer.writeln('All tickets are booked.');
    } else {
      String? lastDoctor;
      for (final leg in pending) {
        if (leg.doctor != lastDoctor) {
          if (lastDoctor != null) buffer.writeln('');
          buffer.writeln(doctorDisplay(leg.doctor));
          lastDoctor = leg.doctor;
        }
        final travelDate = DateFormat('EEE, d MMM yyyy').format(_dateFor(leg));
        final campDate = DateFormat('d MMM').format(leg.campDate);
        buffer.writeln(
          '- ${leg.from} -> ${leg.to}  |  $travelDate  |  ${leg.kind}  |  camp: ${leg.campPlace} $campDate',
        );
      }
    }

    await Clipboard.setData(ClipboardData(text: buffer.toString().trimRight()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          pending.isEmpty
              ? 'Copied summary (no pending tickets).'
              : 'Copied ${pending.length} pending ticket${pending.length == 1 ? '' : 's'} to clipboard.',
        ),
      ),
    );
  }

  Future<void> _copyBackupJson() async {
    final json = _storage.exportJson(_state);
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Backup JSON copied to clipboard.')),
    );
  }

  Future<void> _restoreBackupJson() async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore backup JSON'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paste a previously exported backup JSON. This will replace the current plan and booking state.',
                style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                maxLines: 12,
                decoration: const InputDecoration(
                  hintText: '{ "schemaVersion": 2, ... }',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    final text = controller.text;
    controller.dispose();
    if (confirmed != true || !mounted) return;

    try {
      final restored = _storage.importJson(text);
      setState(() {
        _visits = [...restored.visits]..sort(_compareVisits);
        _booked = {...restored.booked};
        _dateOverrides = {...restored.dateOverrides};

        _loadError = null;
        _rawCorruptBackup = null;
        _doctorFilter = 'All';
        _tab = 0;
      });
      await _save();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Backup restored (${_visits.length} visits).')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not restore backup: $e')),
      );
    }
  }

  Future<void> _clearPlan() async {
    if (_syncing) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Wait for cloud sync to finish before clearing the plan.')),
      );
      return;
    }
    final signedIn = _isSignedIn;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear the current plan?'),
        content: SingleChildScrollView(
          child: Text(
            'This clears visits, booking marks and travel-date changes on this device, '
            'and attempts to cancel its ticket reminders. Daily reminder settings stay unchanged.\n\n'
            '${signedIn ? 'You are signed in: the shared cloud plan will also be cleared. Other updated devices will ask before replacing a local plan. An internet connection is required.' : 'You are not signed in: any cloud plan will NOT be cleared and may return when you sign in.'}\n\n'
            '${_rawCorruptBackup != null ? 'Copy the raw corrupted data first if you need to recover it.\n\n' : ''}'
            'This cannot be undone unless you have a backup. Consider copying a backup first.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Clear plan'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    if (_syncing || _isSignedIn != signedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sync status changed. Please review and confirm again.')),
      );
      return;
    }

    const empty = AppState.empty();
    var cloudCleared = false;
    _applyingRemote = true;
    setState(() {
      _syncing = true;
      _clearingPlan = true;
    });
    try {
      if (signedIn) {
        final result = await _sync.pushWorkspaceState(empty);
        if (!result.ok) {
          throw StateError(result.message ?? 'Cloud reset failed.');
        }
        cloudCleared = true;
      }
      // Persist an empty state rather than deleting the key: a later launch
      // must not treat this as an uninitialized plan.
      await _storage.save(empty);
      if (!mounted) return;
      setState(() {
        _visits = [];
        _booked = {};
        _dateOverrides = {};
        _loadError = null;
        _rawCorruptBackup = null;
        _doctorFilter = 'All';
        _pendingOnly = false;
        _tab = 0;
        _aiResult = null;
        _aiPending = false;
        _syncStatus = signedIn ? 'Synced' : _syncStatus;
        if (signedIn) _lastSyncedAt = DateTime.now();
      });
      _refreshTravelPlan(autoAi: false);
      await _refreshReminderSchedule();
      final remindersCleared = await _refreshTicketReminders();
      if (!mounted) return;
      final message = signedIn
          ? 'Plan cleared on this device and in the shared workspace.'
          : 'Plan cleared on this device. Any cloud plan was not changed.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(remindersCleared
            ? message
            : '$message Some ticket reminders could not be cancelled; reopen the app to retry.'),
      ));
    } catch (error) {
      if (!mounted) return;
      setState(() => _syncStatus = signedIn ? 'Sync error' : _syncStatus);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(cloudCleared
            ? 'The cloud was cleared, but this device could not finish clearing: $error'
            : 'Could not finish clearing. Existing local data was kept. If signed in, check the shared workspace before retrying: $error'),
      ));
    } finally {
      _applyingRemote = false;
      if (mounted) {
        setState(() {
          _syncing = false;
          _clearingPlan = false;
        });
      }
    }
  }

  Future<void> _copyRawCorruptBackup() async {
    final raw = _rawCorruptBackup;
    if (raw == null) return;
    await Clipboard.setData(ClipboardData(text: raw));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Raw saved data copied to clipboard.')),
    );
  }

  Future<void> _showReminderSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Daily pending-ticket reminder',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Get a daily alarm-style reminder with the number of pending train tickets. You can also test the alarm now.',
                    style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700),
                  ),
                  const SizedBox(height: 14),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable daily reminder'),
                    subtitle: Text(_reminderSettings.enabled
                        ? 'Scheduled for ${_reminderSettings.timeLabel}'
                        : 'Off'),
                    value: _reminderSettings.enabled,
                    onChanged: (value) async {
                      await _toggleReminders(value);
                      setSheetState(() {});
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.schedule),
                    title: const Text('Reminder time'),
                    subtitle: Text(_reminderSettings.timeLabel),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await _pickReminderTime();
                      setSheetState(() {});
                    },
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await _sendTestNotification();
                            setSheetState(() {});
                          },
                          icon: const Icon(Icons.notifications_active_outlined),
                          label: const Text('Test alarm'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'The alarm plays for up to one minute. Use Stop or 10-minute Snooze on the reminder notification. Check alarm volume and permissions; Android settings can affect delivery.',
                    style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade600),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  void _showActionsSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.copy_all_outlined),
              title: const Text('Copy pending tickets'),
              subtitle: const Text('WhatsApp-friendly pending ticket summary'),
              onTap: () {
                Navigator.pop(context);
                _copyPendingTickets();
              },
            ),
            if (_sync.isReady)
              ListTile(
                leading: Icon(_isSignedIn ? Icons.cloud_done_outlined : Icons.cloud_outlined),
                title: Text(_isSignedIn ? 'Sync now' : 'Sign in for cloud sync'),
                subtitle: Text(_isSignedIn
                    ? (_signedInEmail ?? 'Signed in')
                    : 'Share plan and booking status across devices'),
                onTap: () {
                  Navigator.pop(context);
                  if (_isSignedIn) {
                    _pullRemote(showFeedback: true);
                  } else {
                    _signInDialog();
                  }
                },
              ),
            if (_isSignedIn)
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Sign out'),
                subtitle: const Text('Stop cloud sync on this device'),
                onTap: () {
                  Navigator.pop(context);
                  _signOut();
                },
              ),
            ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: Text(_reminderSettings.enabled ? 'Reminder: ${_reminderSettings.timeLabel}' : 'Daily reminders off'),
              subtitle: const Text('Daily pending-ticket reminder notification'),
              onTap: () {
                Navigator.pop(context);
                _showReminderSettings();
              },
            ),
            ListTile(
              leading: const Icon(Icons.manage_search_outlined),
              title: const Text('Manage confirmed mappings'),
              subtitle: const Text('Review, edit or remove location and doctor aliases'),
              onTap: () { Navigator.pop(context); _manageMappings(); },
            ),
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('Copy backup JSON'),
              subtitle: const Text('Export the full plan and booking state'),
              onTap: () {
                Navigator.pop(context);
                _copyBackupJson();
              },
            ),
            ListTile(
              leading: const Icon(Icons.restore_outlined),
              title: const Text('Restore backup JSON'),
              subtitle: const Text('Replace current data from a backup'),
              onTap: () {
                Navigator.pop(context);
                _restoreBackupJson();
              },
            ),
            ListTile(
              leading: const Icon(Icons.restart_alt),
              title: const Text('Clear plan'),
              subtitle: const Text('Remove visits, ticket status and travel-date changes'),
              onTap: () {
                Navigator.pop(context);
                _clearPlan();
              },
            ),
            if (_rawCorruptBackup != null)
              ListTile(
                leading: const Icon(Icons.warning_amber_rounded, color: Color(0xffb45d14)),
                title: const Text('Copy raw corrupted data'),
                subtitle: const Text('For manual recovery'),
                onTap: () {
                  Navigator.pop(context);
                  _copyRawCorruptBackup();
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _clearingPlan) {
      return const _LoadingScreen();
    }
    final title = ['Overview', 'Ticket checklist', 'Tour plan', 'Travel plan'][_tab];
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            const Text(
              'KARUNYA HRUDAYALAYA  ·  SWIZTON MEDCARE',
              style: TextStyle(
                fontSize: 9,
                letterSpacing: 1.1,
                fontWeight: FontWeight.w600,
                color: Color(0xff647381),
              ),
            ),
          ],
        ),
        actions: [
          if (_sync.isReady)
            IconButton(
              tooltip: _isSignedIn ? 'Cloud sync: $_syncStatus' : 'Sign in for cloud sync',
              onPressed: _syncing
                  ? null
                  : () {
                      if (_isSignedIn) {
                        _pullRemote(showFeedback: true);
                      } else {
                        _signInDialog();
                      }
                    },
              icon: _syncing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(_isSignedIn ? Icons.cloud_done_outlined : Icons.cloud_off_outlined),
            ),
          IconButton(
            tooltip: 'Copy pending tickets',
            onPressed: _copyPendingTickets,
            icon: const Icon(Icons.copy_all_outlined),
          ),
          IconButton(
            tooltip: 'Import tour plan',
            onPressed: _importPlan,
            icon: const Icon(Icons.file_upload_outlined),
          ),
          IconButton(
            tooltip: 'More actions',
            onPressed: _showActionsSheet,
            icon: const Icon(Icons.more_vert),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: IndexedStack(
          index: _tab,
          children: [_overview(), _tickets(), _plan(), _generatedPlan()],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Icon(Icons.train_outlined),
            selectedIcon: Icon(Icons.train),
            label: 'Tickets',
          ),
          NavigationDestination(
            icon: Icon(Icons.event_note_outlined),
            selectedIcon: Icon(Icons.event_note),
            label: 'Tour plan',
          ),
          NavigationDestination(
            icon: Icon(Icons.route_outlined),
            selectedIcon: Icon(Icons.route),
            label: 'Travel plan',
          ),
        ],
      ),
    );
  }

  Widget _generatedPlan() => TravelPlanPanel(
    plan: _travelPlan, validation: _travelValidation, doctors: _doctors, aiBusy: _aiBusy, aiResult: _aiResult, autoReview: _autoAiReview,
    onGenerate: _generateTravelPlan, onVerify: () => _verifyWithAi(manual: true), onIssues: _reviewIssues, onCorrections: _applyCorrections,
    onRegenerate: _regenerateTravelPlan, onCopy: _copyAllRoutes, onCopyDiagnostics: _copyAiDiagnostics,
    onAutoReview: (value) => setState(() => _autoAiReview = value), onSignIn: _signInDialog,
  );

  Future<void> _copyAiDiagnostics() async {
    await Clipboard.setData(ClipboardData(text: formatAiDiagnostics(_aiResult)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('AI diagnostics copied. No keys or plan details are included.')));
  }

  Future<void> _copyAllRoutes() async {
    await Clipboard.setData(ClipboardData(text: formatTravelRoutes(_travelPlan, _doctors)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('All routes copied to clipboard.')));
  }

  Future<void> _reviewIssues() async {
    final deterministic = _travelValidation.issues;
    final aiIssues = _aiBusy ? <AiIssue>[] : (_aiResult?.review?.issues ?? const <AiIssue>[]);
    final aiEmptyMessage = aiReviewEmptyMessage(busy: _aiBusy, result: _aiResult, automaticIssueCount: deterministic.length);
    final unresolved = _travelPlan.campaigns.where((c) => c.unresolved).toList();
    await showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: const Text('Review Issues'),
      content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Automatic validation', style: TextStyle(fontWeight: FontWeight.w800)),
        if (deterministic.isEmpty) const Text('No deterministic issues found.'),
        for (final issue in deterministic) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${issue.severity == ValidationSeverity.error ? 'ERROR' : 'REVIEW'}: ${issue.message}${issue.type == 'scheduling_conflict' ? '\nSuggested action: Confirm the doctor’s location and date before booking.' : ''}')),
        if (unresolved.isNotEmpty) ...[
          const SizedBox(height: 10), const Text('Unresolved locations', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final campaign in unresolved) TextButton(onPressed: () { Navigator.pop(context); _resolveLocation(campaign); }, child: Text('Resolve ${campaign.originalLocation}')),
        ],
        const SizedBox(height: 12), const Text('AI review suggestions (advisory only)', style: TextStyle(fontWeight: FontWeight.w800)),
        if (aiIssues.isEmpty) Text(aiEmptyMessage),
        for (final issue in aiIssues) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${issue.severity.toUpperCase()}: ${issue.description}\nSuggested action: ${issue.suggestedAction}')),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    ));
  }

  Future<void> _resolveLocation(TravelCampaign campaign) async {
    final raw = campaign.originalLocation;
    final candidates = LocationResolver(aliases: _locationAliases).resolve(raw).candidates;
    final controller = TextEditingController();
    final choice = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text('Confirm location: $raw'),
      content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('No nearest station is substituted automatically.'),
        for (final code in candidates) if (stationByCode(code) != null) TextButton(onPressed: () => Navigator.pop(context, code), child: Text('$code — ${stationByCode(code)!.name}')),
        TextField(controller: controller, decoration: const InputDecoration(labelText: 'Verified Kerala station code (optional)')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(context, 'keep'), child: const Text('Keep original')), FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim().toUpperCase()), child: const Text('Confirm code'))],
    ));
    controller.dispose();
    if (choice == null || choice.isEmpty || !mounted) return;
    final station = choice == 'keep' ? null : stationByCode(choice);
    if (choice != 'keep' && station == null) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That station code is not in the verified Kerala dataset.'))); return; }
    final alias = LocationAlias(alias: raw, location: station?.name ?? raw, stationCode: station?.code, status: station == null ? CampaignLocationStatus.unknown : CampaignLocationStatus.verified);
    await _aliasRepository.saveLocation(alias);
    if (!mounted) return;
    setState(() {
      _locationAliases = [..._locationAliases.where((a) => locationKey(a.alias) != locationKey(raw)), alias];
      _visits = _visits.map((visit) {
        if ((visit.doctorId ?? legacyDoctorId(visit.doctor)) != campaign.doctorId || visit.dateKey != dateKey(campaign.date) || (visit.originalLocation ?? visit.placeLabel) != raw) return visit;
        if (station?.code == 'TCR' || station?.code == 'TVC') return CampVisit(doctor: visit.doctor, doctorId: visit.doctorId, date: visit.date, city: station!.code == 'TCR' ? CampCity.thrissur : CampCity.trivandrum, originalLocation: raw);
        return CampVisit(doctor: visit.doctor, doctorId: visit.doctorId, date: visit.date, city: CampCity.custom, customPlace: station?.name ?? raw, travelFrom: 'TIR', includeReturn: true, originalLocation: raw, stationCode: station?.code, locationStatus: station == null ? CampaignLocationStatus.unknown : CampaignLocationStatus.verified, locationConfirmed: true);
      }).toList();
      _reconcileAfterVisitChange();
    });
    await _save();
  }

  Future<void> _manageMappings() async {
    await showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: const Text('Confirmed mappings'),
      content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Location aliases', style: TextStyle(fontWeight: FontWeight.w800)),
        TextButton.icon(onPressed: () { Navigator.pop(context); _editLocationAlias(const LocationAlias(alias: '', location: '')); }, icon: const Icon(Icons.add_location_alt_outlined), label: const Text('Add location alias')),
        if (_locationAliases.isEmpty) const Text('No saved location aliases.'),
        for (final alias in _locationAliases) ListTile(dense: true, title: Text(alias.alias), subtitle: Text(alias.stationCode ?? alias.location), trailing: Row(mainAxisSize: MainAxisSize.min, children: [IconButton(tooltip: 'Edit location alias', icon: const Icon(Icons.edit_outlined), onPressed: () { Navigator.pop(context); _editLocationAlias(alias); }), IconButton(tooltip: 'Remove location alias', icon: const Icon(Icons.delete_outline), onPressed: () async { await _aliasRepository.removeLocation(alias.alias); await _loadAliases(autoAi: true); if (context.mounted) Navigator.pop(context); })])),
        const SizedBox(height: 10), const Text('Doctor aliases', style: TextStyle(fontWeight: FontWeight.w800)),
        TextButton.icon(onPressed: () { Navigator.pop(context); _editDoctorAlias(DoctorAlias(alias: '', doctorId: _doctors.isEmpty ? defaultDoctors.first.id : _doctors.first.id)); }, icon: const Icon(Icons.person_add_alt_outlined), label: const Text('Add doctor alias')),
        if (_doctorAliases.isEmpty) const Text('No saved doctor aliases.'),
        for (final alias in _doctorAliases) ListTile(dense: true, title: Text(alias.alias), subtitle: Text(alias.doctorId), trailing: Row(mainAxisSize: MainAxisSize.min, children: [IconButton(tooltip: 'Edit doctor alias', icon: const Icon(Icons.edit_outlined), onPressed: () { Navigator.pop(context); _editDoctorAlias(alias); }), IconButton(tooltip: 'Remove doctor alias', icon: const Icon(Icons.delete_outline), onPressed: () async { await _aliasRepository.removeDoctorAlias(alias.alias); await _loadAliases(autoAi: true); if (context.mounted) Navigator.pop(context); })])),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    ));
  }

  Future<void> _editLocationAlias(LocationAlias alias) async {
    final name = TextEditingController(text: alias.alias);
    final location = TextEditingController(text: alias.location);
    final code = TextEditingController(text: alias.stationCode ?? '');
    final save = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Edit location alias'), content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: name, decoration: const InputDecoration(labelText: 'Alias')), TextField(controller: location, decoration: const InputDecoration(labelText: 'Location name')), TextField(controller: code, decoration: const InputDecoration(labelText: 'Verified Kerala code (optional)'))])), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save'))]));
    if (save == true && name.text.trim().isNotEmpty && location.text.trim().isNotEmpty) {
      final station = stationByCode(code.text.trim());
      if (code.text.trim().isNotEmpty && station == null) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Station code is not verified.'))); }
      else if (isDubai(name.text) || isDubai(location.text)) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Dubai is always excluded and cannot be mapped.'))); }
      else { if (alias.alias.isNotEmpty && locationKey(name.text) != locationKey(alias.alias)) await _aliasRepository.removeLocation(alias.alias); final locationName = station?.name ?? location.text.trim(); final status = station != null ? CampaignLocationStatus.verified : (const LocationResolver().resolve(locationName).status == CampaignLocationStatus.outside || (alias.status == CampaignLocationStatus.outside && locationKey(locationName) == locationKey(alias.location)) ? CampaignLocationStatus.outside : CampaignLocationStatus.unknown); await _aliasRepository.saveLocation(LocationAlias(alias: name.text.trim(), location: locationName, stationCode: station?.code, status: status)); await _loadAliases(autoAi: true); }
    }
    name.dispose(); location.dispose(); code.dispose();
  }

  Future<void> _editDoctorAlias(DoctorAlias alias) async {
    final name = TextEditingController(text: alias.alias);
    var selected = alias.doctorId;
    final save = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(title: const Text('Edit doctor alias'), content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: name, decoration: const InputDecoration(labelText: 'Alias')), DropdownButton<String>(value: _doctors.any((d) => d.id == selected) ? selected : null, isExpanded: true, items: [for (final d in _doctors) DropdownMenuItem(value: d.id, child: Text(doctorDisplay(d.name)))], onChanged: (value) => setDialogState(() => selected = value ?? selected))])), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save'))])));
    if (save == true && name.text.trim().isNotEmpty && _doctors.any((d) => d.id == selected)) { if (alias.alias.isNotEmpty && doctorKey(name.text) != doctorKey(alias.alias)) await _aliasRepository.removeDoctorAlias(alias.alias); await _aliasRepository.saveDoctorAlias(DoctorAlias(alias: name.text.trim(), doctorId: selected)); await _loadAliases(autoAi: true); }
    name.dispose();
  }

  Widget _overview() {
    final upcoming = _legs.where((t) => !(_booked[t.id] ?? false)).take(5).toList();
    final monthLabel = _visits.isEmpty
        ? 'No plan loaded'
        : DateFormat('MMMM yyyy').format(_visits.first.date);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (_loadError != null) _corruptDataBanner(),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              colors: [Color(0xff0c625d), Color(0xff15988a)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'MONTHLY TRAVEL PLAN',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                monthLabel,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _heroMetric('${_visits.length}', 'camp visits'),
                  const SizedBox(width: 24),
                  _heroMetric('${_legs.length}', 'train tickets'),
                ],
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                    ),
                    onPressed: _importPlan,
                    icon: const Icon(Icons.add),
                    label: const Text('Import plan'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                    ),
                    onPressed: _copyPendingTickets,
                    icon: const Icon(Icons.copy_all_outlined),
                    label: const Text('Copy pending'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                    onPressed: _generateTravelPlan,
                    icon: const Icon(Icons.route_outlined),
                    label: const Text('Generate Travel Plan'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _statCard(
                'Pending',
                '$_pendingCount',
                Icons.pending_actions,
                const Color(0xffb45d14),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _statCard(
                'Booked',
                '$_bookedCount',
                Icons.task_alt,
                const Color(0xff0c8178),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Needs attention',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            TextButton(
              onPressed: () => setState(() {
                _tab = 1;
                _pendingOnly = true;
              }),
              child: const Text('All pending'),
            ),
          ],
        ),
        if (upcoming.isEmpty)
          _legs.isEmpty
              ? const _EmptyState(
                  icon: Icons.train_outlined,
                  title: 'No tickets yet',
                  subtitle: 'Import a plan or add a visit to get started.',
                )
              : const _EmptyState(
                  icon: Icons.celebration_outlined,
                  title: 'All tickets booked',
                  subtitle: 'Nothing is waiting for a booking right now.',
                )
        else
          ...upcoming.map((leg) => _ticketCard(leg, compact: true)),
        const SizedBox(height: 12),
        _syncCard(),
        const SizedBox(height: 10),
        _reminderCard(),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline, color: Color(0xff0d8178)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Prototype safety note', style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(
                        'Data is cached on this device. When signed in, changes sync to the shared Supabase workspace for manager/staff devices. Always confirm suggested travel dates against the actual train timetable before booking.',
                        style: TextStyle(color: Colors.blueGrey.shade700, height: 1.35, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _corruptDataBanner() {
    return Card(
      color: const Color(0xfffff3f0),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Color(0xffb42318)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Saved data could not be read',
                    style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xff8a1c13)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Your previous saved data was not loaded automatically, so nothing was overwritten. You can copy the raw data for recovery, restore a backup, or start fresh.',
              style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade800, height: 1.35),
            ),
            if (_loadError != null) ...[
              const SizedBox(height: 6),
              Text(
                _loadError!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: Color(0xff7a4a12)),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _rawCorruptBackup == null ? null : _copyRawCorruptBackup,
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  label: const Text('Copy raw data'),
                ),
                OutlinedButton.icon(
                  onPressed: _restoreBackupJson,
                  icon: const Icon(Icons.restore_outlined, size: 16),
                  label: const Text('Restore backup'),
                ),
                TextButton(
                  onPressed: _clearPlan,
                  child: const Text('Start empty'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _syncCard() {
    final signedIn = _isSignedIn;
    final ready = _sync.isReady;
    final subtitle = !ready
        ? (SupabaseConfig.isConfigured
            ? 'Supabase is configured, but cloud sync could not be initialized. Check your connection and restart the app.'
            : 'Supabase is not configured for this build.')
        : signedIn
            ? 'Signed in as ${_signedInEmail ?? 'staff user'}. $_syncStatus${_lastSyncedAt != null ? ' · ${DateFormat('d MMM, h:mm a').format(_lastSyncedAt!)}' : ''}'
            : 'Sign in to share the plan and booking status across manager/staff devices.';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  signedIn ? Icons.cloud_done_outlined : Icons.cloud_outlined,
                  color: const Color(0xff0d8178),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Cloud sync (Supabase)', style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700, height: 1.35),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (ready && !signedIn)
                  FilledButton.tonalIcon(
                    onPressed: _signInDialog,
                    icon: const Icon(Icons.login),
                    label: const Text('Sign in'),
                  ),
                if (ready && signedIn)
                  OutlinedButton.icon(
                    onPressed: _syncing ? null : () => _pullRemote(showFeedback: true),
                    icon: const Icon(Icons.sync),
                    label: const Text('Sync now'),
                  ),
                if (ready && signedIn)
                  TextButton(
                    onPressed: _signOut,
                    child: const Text('Sign out'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _reminderCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.notifications_active_outlined, color: Color(0xff0d8178)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Daily pending-ticket reminder', style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(
                        _reminderSettings.enabled
                            ? 'Scheduled daily at ${_reminderSettings.timeLabel}. ${_notificationPermissionGranted ? 'Notifications allowed.' : 'Notification permission may be needed.'}'
                            : 'Get a daily reminder when tickets are still pending.',
                        style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700, height: 1.35),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _reminderSettings.enabled,
                  onChanged: _toggleReminders,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _pickReminderTime,
                  icon: const Icon(Icons.schedule),
                  label: Text('Time: ${_reminderSettings.timeLabel}'),
                ),
                OutlinedButton.icon(
                  onPressed: _sendTestNotification,
                  icon: const Icon(Icons.notification_add_outlined),
                  label: const Text('Test alarm'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroMetric(String value, String label) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 22, color: Colors.white, fontWeight: FontWeight.w800),
          ),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      );

  Widget _statCard(String label, String value, IconData icon, Color color) => Card(
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: .12),
                foregroundColor: color,
                child: Icon(icon, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(color: Colors.blueGrey.shade600, fontSize: 12)),
                    Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 21)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _tickets() {
    final doctors = _doctorNames;
    final filtered = _legs.where((leg) {
      if (_pendingOnly && (_booked[leg.id] ?? false)) return false;
      if (_doctorFilter != 'All' && leg.doctor != _doctorFilter) return false;
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${filtered.length} journey${filtered.length == 1 ? '' : 's'} · $_pendingCount pending total',
                      style: TextStyle(color: Colors.blueGrey.shade700, fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy pending tickets',
                    onPressed: _copyPendingTickets,
                    icon: const Icon(Icons.copy_all_outlined, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Doctor',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: doctors.contains(_doctorFilter) ? _doctorFilter : 'All',
                          isDense: true,
                          isExpanded: true,
                          items: [
                            const DropdownMenuItem(value: 'All', child: Text('All doctors')),
                            ...doctors.map((d) => DropdownMenuItem(value: d, child: Text(doctorDisplay(d)))),
                          ],
                          onChanged: (value) => setState(() => _doctorFilter = value ?? 'All'),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilterChip(
                    label: const Text('Pending only'),
                    selected: _pendingOnly,
                    onSelected: (v) => setState(() => _pendingOnly = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const _EmptyState(
                  icon: Icons.train_outlined,
                  title: 'No tickets in this view',
                  subtitle: 'Import a tour plan or change the filters.',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  children: [
                    for (final leg in filtered) _ticketCard(leg),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _ticketCard(TicketLeg leg, {bool compact = false}) {
    final booked = _booked[leg.id] ?? false;
    final travelDate = _dateFor(leg);
    final isOverridden = dateKey(travelDate) != dateKey(leg.suggestedDate);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _editTicketReminder(leg),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    doctorDisplay(leg.doctor),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: booked ? const Color(0xffe3f4ed) : const Color(0xfffff0dc),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    booked ? 'BOOKED' : 'PENDING',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: booked ? const Color(0xff16704e) : const Color(0xffa3510b),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _stationPill(leg.from)),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 9),
                  child: Icon(Icons.arrow_forward, size: 17, color: Color(0xff647381)),
                ),
                Expanded(child: _stationPill(leg.to)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    leg.kind,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 10, color: Colors.blueGrey.shade600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                const Icon(Icons.calendar_month_outlined, size: 16, color: Color(0xff61717c)),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    DateFormat('EEE, d MMM yyyy').format(travelDate),
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Edit train travel date',
                  onPressed: () => _changeDate(leg),
                  icon: const Icon(Icons.edit_calendar_outlined, size: 17),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: _ticketReminders[leg.id]?.enabled == true ? 'Edit ticket reminder' : 'Add ticket reminder',
                  onPressed: () => _editTicketReminder(leg),
                  icon: Icon(
                    _ticketReminders[leg.id]?.enabled == true ? Icons.alarm_on : Icons.add_alarm_outlined,
                    size: 18,
                    color: _ticketReminders[leg.id]?.enabled == true ? const Color(0xff0d8178) : null,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => _setBooked(leg, !booked),
                  icon: Icon(booked ? Icons.undo : Icons.check_circle_outline, size: 17),
                  label: Text(booked ? 'Undo' : 'Mark booked'),
                ),
              ],
            ),
            if (leg.kind == 'Between camps')
              Text(
                'Next camp: ${leg.campPlace} · ${DateFormat('d MMM').format(leg.campDate)}',
                style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade600),
              ),
            if (isOverridden)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Travel date edited (suggested: ${DateFormat('d MMM').format(leg.suggestedDate)}).',
                  style: const TextStyle(fontSize: 10, color: Color(0xff0d6f67)),
                ),
              )
            else if (!compact && !booked)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  'Suggested date — confirm against the train timetable before booking.',
                  style: TextStyle(fontSize: 10, color: Colors.orange.shade900),
                ),
              ),
            if (_ticketReminders[leg.id]?.enabled == true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    const Icon(Icons.alarm_on, size: 14, color: Color(0xff0d8178)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        'Reminder: ${DateFormat('EEE, d MMM yyyy · h:mm a').format(_ticketReminders[leg.id]!.scheduledAt)}',
                        style: const TextStyle(fontSize: 11, color: Color(0xff0d6f67), fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _stationPill(String station) => Tooltip(
        message: station,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xffedf4f5),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            station,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .5),
          ),
        ),
      );

  Widget _plan() {
    final sorted = [..._visits]..sort(_compareVisits);
    final groups = <String, List<CampVisit>>{};
    for (final visit in sorted) {
      final key = '${dateKey(visit.date)}|${visit.placeLabel.toUpperCase()}';
      groups.putIfAbsent(key, () => []).add(visit);
    }

    final doctorCount = _visits.map((v) => v.doctor).toSet().length;
    final cityCount = _visits.map((v) => v.placeLabel.toUpperCase()).toSet().length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Tour plan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(
                        _visits.isEmpty
                            ? 'Imported visits, grouped by camp date.'
                            : '${_visits.length} visit${_visits.length == 1 ? '' : 's'} · $doctorCount doctor${doctorCount == 1 ? '' : 's'} · $cityCount ${cityCount == 1 ? 'place' : 'places'}',
                        style: const TextStyle(fontSize: 12, color: Color(0xff60717c)),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Add visit',
                  onPressed: () => _editVisit(),
                  icon: const Icon(Icons.add_circle_outline),
                ),
                FilledButton.tonalIcon(
                  onPressed: _importPlan,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Import'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (groups.isEmpty)
          const _EmptyState(
            icon: Icons.event_busy,
            title: 'No visits yet',
            subtitle: 'Import a monthly plan or add visits manually to get started.',
          ),
        ...groups.entries.map((entry) {
          final visits = entry.value;
          final day = visits.first.date;
          final firstVisit = visits.first;
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 45,
                        height: 48,
                        decoration: BoxDecoration(
                          color: const Color(0xffe6f3f1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              DateFormat('d').format(day),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xff0d8178),
                              ),
                            ),
                            Text(
                              DateFormat('MMM').format(day).toUpperCase(),
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: Color(0xff0d8178),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(DateFormat('EEEE').format(day), style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              firstVisit.isManualRoute
                                  ? firstVisit.placeLabel
                                  : '${firstVisit.placeLabel} (${firstVisit.stationLabel})',
                              style: TextStyle(color: Colors.blueGrey.shade600, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.location_on_outlined, color: Color(0xff0d8178)),
                    ],
                  ),
                  const Divider(height: 22),
                  Column(
                    children: visits.map((v) {
                      final index = _visits.indexOf(v);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: const CircleAvatar(radius: 16, child: Icon(Icons.person_outline, size: 17)),
                        title: Text(
                          doctorDisplay(v.doctor),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          v.isManualRoute ? '${v.travelFrom} → ${v.placeLabel}' : v.placeLabel,
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit visit',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _editVisit(index: index < 0 ? null : index, initial: v),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                            ),
                            IconButton(
                              tooltip: 'Delete visit',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _deleteVisit(v),
                              icon: const Icon(Icons.delete_outline, size: 18),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}


class _LoadingScreen extends StatefulWidget {
  const _LoadingScreen();

  @override
  State<_LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<_LoadingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xff084f4c), Color(0xff0d8178), Color(0xff1aa79a)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: FadeTransition(
              opacity: _fade,
              child: SlideTransition(
                position: _slide,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 128,
                      height: 128,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(36),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 30,
                            offset: Offset(0, 14),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(26),
                        child: Image.asset(
                          'assets/icon/app_icon.png',
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Container(
                            color: const Color(0xff0d8178),
                            child: const Icon(Icons.train_rounded, color: Colors.white, size: 56),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    const Text(
                      'Karunya Camp',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'TRAVEL DESK',
                      style: TextStyle(
                        color: Color(0xffd7f3ef),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 3.2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Karunya Hrudayalaya  ·  Swizton Medcare',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 36),
                    SizedBox(
                      width: 132,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          backgroundColor: Colors.white.withValues(alpha: 0.18),
                          valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Loading your travel plan…',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.title, required this.subtitle});
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: const Color(0xff91a2aa)),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 5),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.blueGrey.shade600, fontSize: 12),
            ),
          ],
        ),
      );
}

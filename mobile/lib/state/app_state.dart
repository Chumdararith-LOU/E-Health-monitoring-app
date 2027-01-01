// Local-only store (no backend). It plays the role the REST API will play
// later: every read goes through canView(), every write through canRecord() /
// canEditReading(), so the screens already behave as they will with the real
// server (NFR-03). Data and settings are saved on the phone.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../api/reports_repository.dart';
import '../data/dates.dart';
import '../data/local_db.dart';
import '../data/people.dart';
import '../data/stats.dart';
import '../data/types.dart';
import '../screens/auth/accounts_api.dart';
import '../l10n/strings.dart';
import 'sync_service.dart';
import 'reminder_service.dart';

const _storageKey = 'ehealth-demo-v1';

/// Bottom tabs. Enum declaration order is the bar order; roles only hide tabs.
enum AppTab { home, history, record, reports, settings }

final _rand = math.Random();

String newId(String prefix) =>
    '$prefix-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-${_rand.nextInt(1 << 30).toRadixString(36)}';

class AppState extends ChangeNotifier {
  AppState({
    bool persist = true,
    bool enableLiveApi = true,
    ApiClient? api,
    ReportsRepository? reportsRepo,
    LocalDb? localDb,
    DataState? initialData, // only tests start with data; the app starts empty
  })  : _persist = persist,
        _enableLiveApi = enableLiveApi,
        api = api ?? ApiClient(),
        data = initialData ?? const DataState.empty(),
        _localDb = localDb ?? (persist ? LocalDb() : null) {
    this.reportsRepo = reportsRepo ?? ApiReportsRepository(this.api);
    if (_localDb != null) {
      _syncService = SyncService(api: this.api, localDb: _localDb);
    }
  }

  final bool _persist;
  final bool _enableLiveApi;
  final ApiClient api;
  late final ReportsRepository reportsRepo;
  final LocalDb? _localDb;
  SyncService? _syncService;
  final ReminderService _reminderService = ReminderService();

  bool ready = false;
  DataState data;
  Settings settings = const Settings();
  String? userId;
  String? token;
  String? selectedPatientId;
  int pendingSyncCount = 0;
  bool isSyncing = false;
  DateTime? lastSyncedAt;

  /// The people I can see, with their newest reading and flags (from `GET /overview`).
  List<OverviewPerson> overview = const [];

  /// People who asked to see my data and wait for my answer.
  int pendingRequests = 0;

  /// Whose data is saved on this phone. Someone else signing in starts from nothing.
  String? _dataOwnerId;

  /// People who share their data with the signed-in account (from `GET /sharing`).
  Set<String> _sharedOwnerIds = {};

  /// Current bottom tab (not saved).
  AppTab tab = AppTab.home;

  Timer? _saveTimer;
  I18n? _i18n;
  bool _disposed = false;

  // ---------- load & save ----------

  Future<void> load() async {
    if (_persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_storageKey);
        if (raw != null) {
          final saved = jsonDecode(raw) as Map<String, dynamic>;
          userId = saved['userId'] as String?;
          token = saved['token'] as String?;
          selectedPatientId = saved['selectedPatientId'] as String?;
          pendingRequests = (saved['pendingRequests'] as num?)?.toInt() ?? 0;
          overview = [
            for (final o in (saved['overview'] as List<dynamic>? ?? const []))
              OverviewPerson.fromJson(o as Map<String, dynamic>),
          ];
          settings = Settings.fromJson(
              saved['settings'] as Map<String, dynamic>? ?? {});
        }
      } catch (_) {
        // corrupted prefs → continue with defaults
      }
    }
    if (_localDb != null) {
      try {
        data = await _localDb.loadSnapshot();
        _dataOwnerId = await _localDb.getMeta('owner_user_id');
        pendingSyncCount = await _localDb.countPendingSync();
      } catch (_) {
        // fallback to in-memory seed if SQLite fails to open
      }
    }
    ready = true;
    notifyListeners();
    unawaited(_syncReminder());
  }

  void _changed() {
    notifyListeners();
    if (!_persist) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _storageKey,
          jsonEncode({
            'settings': settings.toJson(),
            'userId': userId,
            'token': token,
            'selectedPatientId': selectedPatientId,
            'pendingRequests': pendingRequests,
            'overview': [for (final o in overview) o.toJson()],
          }),
        );
      } catch (_) {
        // saving prefs is best effort
      }
    });
  }

  Future<bool> syncNow() async {
    final activeToken = token;
    final service = _syncService;
    if (!_enableLiveApi ||
        activeToken == null ||
        service == null ||
        isSyncing) {
      return false;
    }
    isSyncing = true;
    notifyListeners();
    final res = await service.syncNow(token: activeToken);
    isSyncing = false;
    if (_disposed) return false;
    final before = data;
    data = res.snapshot;
    _keepShared(before);
    pendingSyncCount = res.pendingCount;
    final u = user;
    if (u != null && u.role == Role.patient && _localDb != null) {
      final reminder = await _localDb.getReminder(u.id);
      if (reminder != null) {
        settings = settings.copyWith(
          reminderOn: reminder.enabled,
          reminderMinutes: reminder.minutesAfterMidnight,
        );
      }
      await _syncReminder();
    }
    if (res.ok) {
      lastSyncedAt = DateTime.now();
    }
    notifyListeners();
    return res.ok;
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    super.dispose();
  }

  // ---------- derived ----------

  I18n get i18n {
    final cached = _i18n;
    if (cached != null &&
        cached.lang == settings.lang &&
        cached.numerals == settings.numerals) {
      return cached;
    }
    return _i18n = I18n(settings.lang, settings.numerals);
  }

  AppUser? userById(String? id) {
    for (final u in data.users) {
      if (u.id == id) return u;
    }
    return null;
  }

  AppUser? get user => userById(userId);

  // A link where someone shares their data with me. `caretaker` stands for write permission.
  bool _sharesWithMe(String ownerId, {bool write = false}) =>
      token != null &&
      data.links.any((l) =>
          l.userId == userId &&
          l.patientId == ownerId &&
          l.status == LinkStatus.active &&
          (!write || l.relation == LinkRelation.caretaker));

  /// Patients this user may see (themselves first, for a patient).
  List<AppUser> get patients {
    final u = user;
    if (u == null) return const [];
    if (u.role == Role.patient) {
      return [
        u,
        ...data.users.where((x) => x.id != u.id && _sharesWithMe(x.id))
      ];
    }
    final ids = {
      for (final l in data.links)
        if (l.userId == u.id && l.status == LinkStatus.active) l.patientId,
    };
    return data.users.where((x) => ids.contains(x.id)).toList();
  }

  /// Me, then everyone who shares with me. This is who the person dropdown offers.
  List<AppUser> get people {
    final u = user;
    if (u == null) return const [];
    return [u, ...patients.where((p) => p.id != u.id)];
  }

  /// Whose data History, Reports, Record and Home show. The last person chosen, if they still
  /// share; otherwise me when I have readings of my own, otherwise whoever has the newest data.
  AppUser? get patient {
    final ps = people;
    if (ps.isEmpty) return null;
    final chosen = selectedPatientId;
    if (chosen != null) {
      for (final p in ps) {
        if (p.id == chosen) return p;
      }
    }
    final me = ps.first;
    if (readingsOf(me.id).isNotEmpty) return me;
    AppUser? best;
    DateTime? bestAt;
    for (final p in ps.skip(1)) {
      final rs = readingsOf(p.id);
      if (rs.isNotEmpty &&
          (bestAt == null || rs.first.takenAt.isAfter(bestAt))) {
        best = p;
        bestAt = rs.first.takenAt;
      }
    }
    return best ?? me;
  }

  /// Who a new reading is for: the chosen person if I may add readings for them, otherwise me.
  /// A reading never goes to someone else by accident.
  AppUser? get recordSubject {
    final chosen = patient;
    if (chosen != null && canRecord(chosen.id)) return chosen;
    return user;
  }

  bool canView(String patientId) =>
      patientId == userId || patients.any((p) => p.id == patientId);

  /// Anyone can record for themselves, and for people who gave them "add" permission.
  bool canRecord(String patientId) {
    final u = user;
    if (u == null) return false;
    if (u.id == patientId || _sharesWithMe(patientId, write: true)) return true;
    return u.role == Role.caretaker && canView(patientId);
  }

  /// A patient can edit any of their own readings; a caretaker only the ones they entered.
  bool canEditReading(Reading r) {
    final u = user;
    if (u == null) return false;
    if (r.patientId == u.id) return true;
    if (r.enteredBy != u.id) return false;
    return _sharesWithMe(r.patientId, write: true) ||
        (u.role == Role.caretaker && canView(r.patientId));
  }

  /// Newest first.
  List<Reading> readingsOf(String patientId) {
    if (!canView(patientId)) return const [];
    return data.readings.where((r) => r.patientId == patientId).toList()
      ..sort((a, b) => b.takenAt.compareTo(a.takenAt));
  }

  Reading? todayReadingOf(String patientId) {
    final now = DateTime.now();
    for (final r in readingsOf(patientId)) {
      if (isSameDay(r.takenAt, now)) return r;
    }
    return null;
  }

  Reading? readingById(String id) {
    for (final r in data.readings) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Everyone has every tab: anyone can record their own readings.
  List<AppTab> get visibleTabs => AppTab.values;

  // ---------- actions ----------

  /// Signs in without a server, for tests only.
  @visibleForTesting
  void signInForTest(String id) {
    userId = id;
    token = null;
    selectedPatientId = null;
    tab = AppTab.home;
    _changed();
  }

  /// Real sign-in (`POST /auth/login` or `/auth/register`). Keeps the token and adds the user
  /// to the local data when this phone has not seen them yet.
  void signInWithApi(AppUser apiUser, String apiToken) {
    if (_dataOwnerId != null && _dataOwnerId != apiUser.id) {
      data = const DataState.empty();
      _sharedOwnerIds = {};
      overview = const [];
      pendingRequests = 0;
    }
    final known = userById(apiUser.id);
    if (known == null) {
      data = data.copyWith(users: [...data.users, apiUser]);
    } else if ((apiUser.role == Role.doctor) != (known.role == Role.doctor)) {
      // approved (or no longer) a doctor since this phone last saw them
      setUserRole(known.id, apiUser.role, notify: false);
    }
    final sameAccount = _dataOwnerId == apiUser.id;
    userId = apiUser.id;
    token = apiToken;
    if (!sameAccount) {
      selectedPatientId = null; // the same account keeps its last choice
    }
    tab = AppTab.home;
    _changed();
    unawaited(_openSession(apiUser, apiToken));
  }

  // After signing in: forget a previous person's data, then load this one's from the server.
  Future<void> _openSession(AppUser apiUser, String activeToken) async {
    final db = _localDb;
    if (db != null) {
      try {
        if (_dataOwnerId != null && _dataOwnerId != apiUser.id) {
          await db.clear();
        }
        await db.upsertUser(apiUser);
        await db.setMeta('owner_user_id', apiUser.id);
      } catch (_) {
        // the phone's database is a cache: carry on without it
      }
    }
    _dataOwnerId = apiUser.id;
    if (!_enableLiveApi) return;
    unawaited(_hydrateFromApi(apiUser.id, activeToken));
    await syncNow();
    await refreshOverview();
  }

  /// Asks the server who I can see and how they are doing. Keeps the old answer when offline.
  Future<void> refreshOverview() async {
    final activeToken = token;
    final me = userId;
    if (!_enableLiveApi || activeToken == null || me == null) return;
    try {
      final people = await api.overview(activeToken);
      var waiting = pendingRequests;
      try {
        waiting = (await api.sharing(activeToken))
            .sharedByMe
            .where((l) => l.pending)
            .length;
      } catch (_) {
        // the list is enough without the count
      }
      if (_disposed || userId != me) return;
      overview = people;
      pendingRequests = waiting;
      _changed();
    } catch (_) {
      // offline: Home keeps what it had
    }
  }

  /// Everyone I can see, with the numbers Home shows: the server's answer when there is one,
  /// otherwise worked out from the readings on this phone.
  List<PersonStatus> get peopleStatus {
    final u = user;
    if (u == null) return const [];
    final rows = overview.any((o) => o.isMe) ? _fromOverview() : _fromLocal();
    return rows..sort(comparePeople);
  }

  List<PersonStatus> _fromOverview() => [
        for (final o in overview)
          if (o.isMe || canView(o.id))
            PersonStatus(
              person: userById(o.id) ?? o.toAppUser(),
              isMe: o.isMe,
              canWrite: canRecord(o.id),
              latestAt: o.latestAt,
              systolic: o.latest['systolic'],
              diastolic: o.latest['diastolic'],
              pulse: o.latest['pulse'],
              glucose: o.latest['glucose'],
              level: worstLevel(
                systolic: o.latest['systolic'],
                diastolic: o.latest['diastolic'],
                pulse: o.latest['pulse'],
                glucose: o.latest['glucose'],
              ),
              recordedToday: o.recordedToday,
              outOfRange7: o.outOfRange7,
              missed7: o.missedDays7,
              needsAttention: o.needsAttention,
            ),
      ];

  List<PersonStatus> _fromLocal() => [
        for (final p in people)
          () {
            final rs = readingsOf(p.id);
            final s = summarize(rs);
            final last = s.latest;
            return PersonStatus(
              person: p,
              isMe: p.id == userId,
              canWrite: canRecord(p.id),
              latestAt: last?.takenAt,
              systolic: last?.systolic,
              diastolic: last?.diastolic,
              pulse: last?.pulse,
              glucose: last?.glucose,
              level: s.latestLevel,
              recordedToday: todayReadingOf(p.id) != null,
              outOfRange7: s.outOfRange7,
              missed7: s.missed7,
              needsAttention: s.attentionScore > 0,
            );
          }(),
      ];

  /// Switches someone between doctor and not, when the server says their role changed.
  void setUserRole(String id, Role role, {bool notify = true}) {
    final u = userById(id);
    if (u == null || u.role == role) return;
    final next = AppUser(
      id: u.id,
      role: role,
      nameEn: u.nameEn,
      nameKm: u.nameKm,
      phone: u.phone,
      age: u.age,
      conditionsEn: u.conditionsEn,
      conditionsKm: u.conditionsKm,
    );
    data = data
        .copyWith(users: [for (final x in data.users) x.id == id ? next : x]);
    unawaited(_localDb?.upsertUser(next));
    if (notify) _changed();
  }

  /// Replaces the people who share with me with what the API says now, then loads their readings.
  Future<void> setSharedWithMe(List<AppUser> owners, List<Link> links) async {
    final me = userId;
    final activeToken = token;
    if (me == null || activeToken == null) return;
    final ids = {for (final o in owners) o.id};
    final gone = _sharedOwnerIds.difference(ids);
    _sharedOwnerIds = ids;
    final known = {for (final u in data.users) u.id};
    data = data.copyWith(
      users: [
        ...data.users,
        for (final o in owners)
          if (!known.contains(o.id)) o
      ],
      links: [
        for (final l in data.links)
          if (l.userId != me) l,
        ...links
      ],
      readings: [
        for (final r in data.readings)
          if (!gone.contains(r.patientId)) r
      ],
    );
    _changed();

    for (final owner in owners) {
      try {
        // saved on the phone too, so a reading added for them can be queued and synced
        await _localDb?.upsertUser(owner);
        final live =
            await api.listPatientReadings(owner.id, token: activeToken);
        if (_disposed || userId != me) return;
        data = data.copyWith(readings: [
          for (final r in data.readings)
            if (r.patientId != owner.id) r,
          ...live,
        ]);
        _changed();
      } catch (_) {
        // offline: keep what we already have
      }
    }
    unawaited(refreshOverview());
  }

  // A sync reloads from the phone's database, which does not hold shared links. Carry them over.
  void _keepShared(DataState before) {
    final me = userId;
    if (me == null || _sharedOwnerIds.isEmpty) return;
    final known = {for (final u in data.users) u.id};
    data = data.copyWith(
      users: [
        ...data.users,
        for (final u in before.users)
          if (_sharedOwnerIds.contains(u.id) && !known.contains(u.id)) u,
      ],
      links: [
        for (final l in data.links)
          if (l.userId != me) l,
        for (final l in before.links)
          if (l.userId == me) l,
      ],
      readings: [
        for (final r in data.readings)
          if (!_sharedOwnerIds.contains(r.patientId)) r,
        for (final r in before.readings)
          if (_sharedOwnerIds.contains(r.patientId)) r,
      ],
    );
  }

  Future<void> _hydrateFromApi(
      String expectedUserId, String activeToken) async {
    try {
      final fields = await api.listCustomFields(token: activeToken);
      if (_disposed || userId != expectedUserId) return;
      data = data.copyWith(fields: fields);
      _changed();
    } catch (_) {
      // Keep local demo fields if offline.
    }

    for (final p in patients) {
      try {
        final live = await api.listPatientReadings(p.id, token: activeToken);
        if (_disposed || userId != expectedUserId) return;
        if (live.isNotEmpty) {
          data = data.copyWith(readings: [
            for (final r in data.readings)
              if (r.patientId != p.id) r,
            ...live,
          ]);
          _changed();
        }
      } catch (_) {
        // Keep local demo readings for unlinked/offline patients.
      }
    }
  }

  void signOut() {
    _sharedOwnerIds = {};
    userId = null;
    token = null;
    selectedPatientId = null;
    _changed();
  }

  void selectPatient(String id) {
    selectedPatientId = id;
    _changed();
  }

  void setTab(AppTab t) {
    if (tab == t) return;
    tab = t;
    notifyListeners();
  }

  void setSettings(Settings s) {
    final previous = settings;
    settings = s;
    _changed();
    final u = user;
    if (u != null && u.role == Role.patient && _localDb != null) {
      unawaited(_localDb
          .upsertReminder(
        patientId: u.id,
        enabled: s.reminderOn,
        minutesAfterMidnight: s.reminderMinutes,
      )
          .then((_) async {
        pendingSyncCount = await _localDb.countPendingSync();
        if (_disposed) return;
        notifyListeners();
      }));
      if (token != null) unawaited(syncNow());
    }
    unawaited(_syncReminder());
    if (previous.reminderOn != s.reminderOn && s.reminderOn) {
      unawaited(_reminderService.requestPermission());
    }
  }

  Future<void> _syncReminder() async {
    final u = user;
    if (u == null || u.role != Role.patient) return;
    await _reminderService.sync(
      enabled: settings.reminderOn,
      minutesAfterMidnight: settings.reminderMinutes,
      recordedToday: todayReadingOf(u.id) != null,
      language: settings.lang.name,
    );
  }

  void saveReading(Reading reading, {String? replaceId}) {
    final saved = Reading(
      id: reading.id,
      patientId: reading.patientId,
      takenAt: reading.takenAt,
      systolic: reading.systolic,
      diastolic: reading.diastolic,
      pulse: reading.pulse,
      glucose: reading.glucose,
      extra: reading.extra,
      enteredBy: reading.enteredBy,
      method: reading.method,
      note: reading.note,
      photoUri: reading.photoUri,
      updatedAt: reading.updatedAt ?? DateTime.now(),
    );
    final existed = data.readings.any((r) => r.id == saved.id);
    data = data.copyWith(readings: [
      for (final r in data.readings)
        if (r.id != saved.id && r.id != replaceId) r,
      saved,
    ]);
    _changed();
    unawaited(_syncReminder());

    if (_localDb != null) {
      unawaited(
          _persistSaveReading(saved, existed: existed, replaceId: replaceId));
    } else if (_enableLiveApi && token != null) {
      unawaited(_syncSaveReading(saved,
          existed: existed, replaceId: replaceId, activeToken: token!));
    }
  }

  Future<void> _persistSaveReading(
    Reading reading, {
    required bool existed,
    required String? replaceId,
  }) async {
    final db = _localDb!;
    if (replaceId != null) {
      await db.markReadingDeleted(replaceId, DateTime.now());
    }
    await db.upsertReading(
      reading,
      syncStatus: existed ? 'pending_update' : 'pending_create',
    );
    pendingSyncCount = await db.countPendingSync();
    if (_disposed) return;
    notifyListeners();
    if (_enableLiveApi && token != null) {
      await syncNow();
      await refreshOverview();
    }
  }

  Future<void> _syncSaveReading(
    Reading reading, {
    required bool existed,
    required String? replaceId,
    required String activeToken,
  }) async {
    try {
      if (replaceId != null) {
        await api.deleteReading(reading.patientId, replaceId,
            token: activeToken);
      }
      final saved = existed
          ? await api.updateReading(reading, token: activeToken)
          : await api.createReading(reading, token: activeToken);
      if (_disposed || token != activeToken) return;
      data = data.copyWith(readings: [
        for (final r in data.readings)
          if (r.id != reading.id && r.id != saved.id) r,
        saved,
      ]);
      _changed();
    } catch (_) {
      // Offline or unlinked → optimistic reading remains stored locally on phone.
    }
  }

  /// Returns the removed reading so it can be restored (Undo).
  Reading? deleteReading(String id) {
    final r = readingById(id);
    data = data.copyWith(
        readings: data.readings.where((x) => x.id != id).toList());
    _changed();
    if (_localDb != null && r != null) {
      unawaited(_persistDeleteReading(r.id));
    } else {
      final activeToken = token;
      if (_enableLiveApi && activeToken != null && r != null) {
        unawaited(api
            .deleteReading(r.patientId, r.id, token: activeToken)
            .catchError((Object _) {}));
      }
    }
    return r;
  }

  Future<void> _persistDeleteReading(String id) async {
    final db = _localDb!;
    await db.markReadingDeleted(id, DateTime.now());
    pendingSyncCount = await db.countPendingSync();
    if (_disposed) return;
    notifyListeners();
    if (_enableLiveApi && token != null) {
      await syncNow();
    }
  }

  void restoreReading(Reading r) => saveReading(r);

  void addNote(String patientId, String text) {
    final u = user;
    if (u == null) return;
    data = data.copyWith(notes: [
      ...data.notes,
      DoctorNote(
          id: newId('n'),
          patientId: patientId,
          authorId: u.id,
          text: text,
          createdAt: DateTime.now()),
    ]);
    _changed();
  }

  void addLink(String patientId, String userId, LinkRelation relation,
      {required bool initiatedByPatient, required LinkStatus status}) {
    data = data.copyWith(links: [
      ...data.links,
      Link(
        id: newId('l'),
        patientId: patientId,
        userId: userId,
        relation: relation,
        status: status,
        initiatedByPatient: initiatedByPatient,
        createdAt: DateTime.now(),
      ),
    ]);
    _changed();
  }

  void approveLink(String id) {
    data = data.copyWith(links: [
      for (final l in data.links)
        l.id == id ? l.copyWith(status: LinkStatus.active) : l
    ]);
    _changed();
  }

  void removeLink(String id) {
    data = data.copyWith(links: data.links.where((l) => l.id != id).toList());
    _changed();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  /// Watches the state: the caller rebuilds on every change.
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Reads the state once, for callbacks.
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

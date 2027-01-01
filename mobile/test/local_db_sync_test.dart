import 'dart:convert';

import 'package:ehealth_mobile/api/api_client.dart';
import 'package:ehealth_mobile/data/local_db.dart';
import 'support/fixtures.dart';
import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test(
      'offline reading saves to SQLite as pending_create and persists across reload',
      () async {
    final db =
        LocalDb(factory: databaseFactoryFfi, dbPath: inMemoryDatabasePath);
    final state = AppState(persist: false, enableLiveApi: false, localDb: db);
    await state.load();
    state.signInForTest('p1');

    final offlineReading = Reading(
      id: 'offline-reading-1',
      patientId: 'p1',
      takenAt: DateTime.utc(2026, 12, 16, 6, 30),
      systolic: 125,
      diastolic: 82,
      pulse: 72,
      glucose: 105,
      enteredBy: 'p1',
      method: EntryMethod.manual,
      note: 'Saved with no internet',
    );

    state.saveReading(offlineReading);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(state.pendingSyncCount, 1);
    final pending = await db.getPendingReadings();
    expect(pending.length, 1);
    expect(pending.first.reading.id, 'offline-reading-1');
    expect(pending.first.syncStatus, 'pending_create');

    final reloaded = await db.loadSnapshot();
    expect(reloaded.readings.any((r) => r.id == 'offline-reading-1'), isTrue);
    await db.close();
  });

  test(
      'syncNow pushes pending readings, applies pulled updates/tombstones, and wipes revoked patients',
      () async {
    final db =
        LocalDb(factory: databaseFactoryFfi, dbPath: inMemoryDatabasePath);
    await db.replaceAll(makeSeed());

    final offlineReading = Reading(
      id: 'offline-reading-2',
      patientId: 'p1',
      takenAt: DateTime.utc(2026, 12, 16, 7, 0),
      systolic: 118,
      diastolic: 76,
      pulse: 68,
      glucose: 96,
      enteredBy: 'p1',
      method: EntryMethod.ocr,
    );
    await db.upsertReading(offlineReading, syncStatus: 'pending_create');
    expect(await db.countPendingSync(), 1);

    final calledPaths = <String>[];
    final api = ApiClient(
      baseUrl: 'http://fake.local/api/v1',
      transport: (method, uri, headers, body) async {
        calledPaths.add('$method ${uri.path}');
        if (method == 'POST' && uri.path.endsWith('/sync/push')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'serverTime': '2026-12-16T07:05:00.000Z',
              'acceptedReadingIds': ['offline-reading-2'],
              'rejectedReadings': [],
              'acceptedReminderPatientIds': [],
              'rejectedReminders': [],
            }),
          );
        }
        if (method == 'GET' && uri.path.endsWith('/sync/pull')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'serverTime': '2026-12-16T07:05:01.000Z',
              'revokedPatientIds': ['p4'],
              'users': [],
              'links': [],
              'customFields': [],
              'readings': [
                {
                  'id': 'server-reading-99',
                  'patientId': 'p1',
                  'enteredBy': 'p1',
                  'measuredAt': '2026-12-16T07:01:00.000Z',
                  'method': 'manual',
                  'note': 'From server',
                  'photoUri': null,
                  'photoStatus': null,
                  'values': {
                    'systolic': 115,
                    'diastolic': 75,
                    'pulse': 66,
                    'glucose': 92
                  },
                  'createdAt': '2026-12-16T07:01:00.000Z',
                  'updatedAt': '2026-12-16T07:01:00.000Z',
                  'deletedAt': null,
                }
              ],
              'doctorNotes': [],
              'reminders': [],
            }),
          );
        }
        return const ApiHttpResponse(statusCode: 404, body: '{}');
      },
    );

    final state =
        AppState(persist: false, enableLiveApi: true, api: api, localDb: db);
    await state.load();
    state.userId = 'p1';
    state.token = 'fake-jwt-token';

    final ok = await state.syncNow();
    expect(ok, isTrue);
    expect(calledPaths, ['POST /api/v1/sync/push', 'GET /api/v1/sync/pull']);
    expect(state.pendingSyncCount, 0);
    expect(state.data.readings.any((r) => r.id == 'server-reading-99'), isTrue);
    expect(state.data.readings.any((r) => r.patientId == 'p4'), isFalse);
    await db.close();
  });

  test('morning reminder persists locally and is queued for sync', () async {
    final db =
        LocalDb(factory: databaseFactoryFfi, dbPath: inMemoryDatabasePath);

    await db.upsertReminder(
      patientId: 'p1',
      enabled: true,
      minutesAfterMidnight: 7 * 60 + 15,
    );

    final saved = await db.getReminder('p1');
    expect(saved, isNotNull);
    expect(saved!.enabled, isTrue);
    expect(saved.minutesAfterMidnight, 435);

    final pending = await db.getPendingReminders();
    expect(pending, hasLength(1));
    expect(pending.first.toPushJson()['minutesAfterMidnight'], 435);

    await db.markRemindersSynced(const ['p1']);
    expect(await db.getPendingReminders(), isEmpty);
    await db.close();
  });

  test('the four built-in measures from a sync are not shown as extra fields',
      () async {
    final db =
        LocalDb(factory: databaseFactoryFfi, dbPath: inMemoryDatabasePath);
    CustomField f(String id, String en) => CustomField(
        id: id,
        nameEn: en,
        nameKm: en,
        unit: 'u',
        decimals: 0,
        min: 0,
        max: 500);
    await db.applyPullResponse(SyncPullData(
      serverTime: '2026-12-19T00:00:00.000Z',
      revokedPatientIds: const [],
      users: const [],
      links: const [],
      fields: [
        f('systolic', 'Systolic'),
        f('diastolic', 'Diastolic'),
        f('pulse', 'Pulse'),
        f('glucose', 'Sugar'),
        f('weight', 'Weight')
      ],
      readings: const [],
      deletedReadingIds: const [],
      notes: const [],
      deletedNoteIds: const [],
    ));
    final snap = await db.loadSnapshot();
    expect(snap.fields.map((x) => x.id), ['weight']);
  });
}

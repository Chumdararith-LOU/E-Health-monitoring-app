import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'types.dart';

/// Blood pressure, pulse and blood sugar have their own boxes. Only extra measures are "fields".
const _builtInFieldIds = {'systolic', 'diastolic', 'pulse', 'glucose'};

/// A pending reading row queued in SQLite for `POST /api/v1/sync/push`.
class PendingReadingRow {
  const PendingReadingRow({
    required this.reading,
    required this.syncStatus,
    this.localPhotoPath,
    this.deletedAt,
  });

  final Reading reading;
  final String syncStatus;
  final String? localPhotoPath;
  final String? deletedAt;

  Map<String, Object?> toPushJson() => {
        'id': reading.id,
        'patientId': reading.patientId,
        'measuredAt': reading.takenAt.toUtc().toIso8601String(),
        'method': reading.method.name,
        'note': reading.note,
        'photoUri': reading.photoUri,
        'values': {
          if (reading.systolic != null) 'systolic': reading.systolic!,
          if (reading.diastolic != null) 'diastolic': reading.diastolic!,
          if (reading.pulse != null) 'pulse': reading.pulse!,
          if (reading.glucose != null) 'glucose': reading.glucose!,
          ...reading.extra,
        },
        'createdAt':
            (reading.updatedAt ?? reading.takenAt).toUtc().toIso8601String(),
        'updatedAt':
            (reading.updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
        if (deletedAt != null) 'deletedAt': deletedAt,
      };
}

class PendingReminderRow {
  const PendingReminderRow({
    required this.patientId,
    required this.enabled,
    required this.minutesAfterMidnight,
    required this.updatedAt,
  });

  final String patientId;
  final bool enabled;
  final int minutesAfterMidnight;
  final DateTime updatedAt;

  Map<String, Object?> toPushJson() => {
        'patientId': patientId,
        'enabled': enabled,
        'minutesAfterMidnight': minutesAfterMidnight,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };
}

/// Payload parsed from `GET /api/v1/sync/pull`.
class SyncPullData {
  const SyncPullData({
    required this.serverTime,
    required this.revokedPatientIds,
    required this.users,
    required this.links,
    required this.fields,
    required this.readings,
    required this.deletedReadingIds,
    required this.notes,
    required this.deletedNoteIds,
    this.reminders = const [],
  });

  final String serverTime;
  final List<String> revokedPatientIds;
  final List<AppUser> users;
  final List<Link> links;
  final List<CustomField> fields;
  final List<Reading> readings;
  final List<String> deletedReadingIds;
  final List<DoctorNote> notes;
  final List<String> deletedNoteIds;
  final List<PendingReminderRow> reminders;
}

/// Local SQLite store (`ehealth_local.db`) for offline viewing and recording.
class LocalDb {
  LocalDb({DatabaseFactory? factory, String? dbPath})
      : _factory = factory ?? databaseFactory,
        _dbPath = dbPath;

  final DatabaseFactory _factory;
  final String? _dbPath;
  Database? _db;

  Future<Database> open() async {
    if (_db != null && _db!.isOpen) return _db!;
    final resolvedPath = _dbPath ??
        p.join(await _factory.getDatabasesPath(), 'ehealth_local.db');
    _db = await _factory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS local_users (
              id TEXT PRIMARY KEY,
              role TEXT NOT NULL,
              name_en TEXT NOT NULL,
              name_km TEXT NOT NULL,
              phone TEXT NOT NULL DEFAULT '',
              age INTEGER,
              conditions_en TEXT,
              conditions_km TEXT,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS local_patient_links (
              id TEXT PRIMARY KEY,
              patient_id TEXT NOT NULL,
              user_id TEXT NOT NULL,
              relation TEXT NOT NULL,
              status TEXT NOT NULL,
              initiated_by_patient INTEGER NOT NULL DEFAULT 0,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS local_links_patient_idx ON local_patient_links (patient_id)',
          );
          await db.execute('''
            CREATE TABLE IF NOT EXISTS local_custom_fields (
              id TEXT PRIMARY KEY,
              name_en TEXT NOT NULL,
              name_km TEXT NOT NULL,
              unit TEXT NOT NULL,
              decimals INTEGER NOT NULL DEFAULT 0,
              min_value REAL NOT NULL,
              max_value REAL NOT NULL,
              normal_min REAL,
              normal_max REAL,
              built_in INTEGER NOT NULL DEFAULT 0,
              active INTEGER NOT NULL DEFAULT 1,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS local_readings (
              id TEXT PRIMARY KEY,
              patient_id TEXT NOT NULL,
              entered_by TEXT NOT NULL,
              measured_at TEXT NOT NULL,
              method TEXT NOT NULL DEFAULT 'manual',
              note TEXT,
              photo_uri TEXT,
              local_photo_path TEXT,
              photo_status TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              deleted_at TEXT,
              sync_status TEXT NOT NULL DEFAULT 'synced'
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS local_readings_patient_idx ON local_readings (patient_id, measured_at)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS local_readings_sync_idx ON local_readings (sync_status)',
          );
          await db.execute('''
            CREATE TABLE IF NOT EXISTS local_reading_values (
              reading_id TEXT NOT NULL REFERENCES local_readings(id) ON DELETE CASCADE,
              field_key TEXT NOT NULL,
              value REAL NOT NULL,
              PRIMARY KEY (reading_id, field_key)
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS local_doctor_notes (
              id TEXT PRIMARY KEY,
              patient_id TEXT NOT NULL,
              author_id TEXT NOT NULL,
              text TEXT NOT NULL,
              created_at TEXT NOT NULL,
              deleted_at TEXT
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS local_notes_patient_idx ON local_doctor_notes (patient_id, created_at)',
          );
          await db.execute('''
            CREATE TABLE IF NOT EXISTS local_reminders (
              patient_id TEXT PRIMARY KEY,
              enabled INTEGER NOT NULL DEFAULT 1,
              minutes_after_midnight INTEGER NOT NULL DEFAULT 390,
              updated_at TEXT NOT NULL,
              sync_status TEXT NOT NULL DEFAULT 'synced'
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS sync_meta (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
        },
      ),
    );
    return _db!;
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  Future<bool> hasData() async {
    final db = await open();
    final res = await db.rawQuery('SELECT count(*) AS n FROM local_users');
    final n = (res.first['n'] as num?)?.toInt() ?? 0;
    return n > 0;
  }

  /// Forget everything saved on this phone: used when someone else signs in.
  Future<void> clear() async {
    final db = await open();
    await db.transaction((txn) async {
      for (final table in [
        'local_reading_values',
        'local_readings',
        'local_doctor_notes',
        'local_patient_links',
        'local_custom_fields',
        'local_reminders',
        'local_users',
        'sync_meta',
      ]) {
        await txn.delete(table);
      }
    });
  }

  Future<void> replaceAll(DataState state,
      {String syncStatus = 'synced'}) async {
    final db = await open();
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.delete('local_reading_values');
      await txn.delete('local_readings');
      await txn.delete('local_doctor_notes');
      await txn.delete('local_patient_links');
      await txn.delete('local_custom_fields');
      await txn.delete('local_users');

      for (final u in state.users) {
        await txn.insert('local_users', {
          'id': u.id,
          'role': u.role.name,
          'name_en': u.nameEn,
          'name_km': u.nameKm,
          'phone': u.phone,
          'age': u.age,
          'conditions_en': u.conditionsEn,
          'conditions_km': u.conditionsKm,
          'updated_at': now,
        });
      }

      for (final l in state.links) {
        await txn.insert('local_patient_links', {
          'id': l.id,
          'patient_id': l.patientId,
          'user_id': l.userId,
          'relation': l.relation.name,
          'status': l.status.name,
          'initiated_by_patient': l.initiatedByPatient ? 1 : 0,
          'created_at': l.createdAt.toUtc().toIso8601String(),
          'updated_at': now,
        });
      }

      for (final f in state.fields) {
        await txn.insert('local_custom_fields', {
          'id': f.id,
          'name_en': f.nameEn,
          'name_km': f.nameKm,
          'unit': f.unit,
          'decimals': f.decimals,
          'min_value': f.min,
          'max_value': f.max,
          'built_in': 0,
          'active': 1,
          'updated_at': now,
        });
      }

      for (final r in state.readings) {
        await _insertReadingTxn(txn, r, syncStatus: syncStatus);
      }

      for (final n in state.notes) {
        await txn.insert('local_doctor_notes', {
          'id': n.id,
          'patient_id': n.patientId,
          'author_id': n.authorId,
          'text': n.text,
          'created_at': n.createdAt.toUtc().toIso8601String(),
          'deleted_at': null,
        });
      }
    });
  }

  Future<void> _insertReadingTxn(
    Transaction txn,
    Reading r, {
    required String syncStatus,
    String? localPhotoPath,
  }) async {
    final now = (r.updatedAt ?? DateTime.now()).toUtc().toIso8601String();
    await txn.insert(
      'local_readings',
      {
        'id': r.id,
        'patient_id': r.patientId,
        'entered_by': r.enteredBy,
        'measured_at': r.takenAt.toUtc().toIso8601String(),
        'method': r.method.name,
        'note': r.note,
        'photo_uri': r.photoUri,
        'local_photo_path': localPhotoPath,
        'created_at': r.takenAt.toUtc().toIso8601String(),
        'updated_at': now,
        'deleted_at': null,
        'sync_status': syncStatus,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await txn.delete('local_reading_values',
        where: 'reading_id = ?', whereArgs: [r.id]);
    final vals = <String, double>{
      if (r.systolic != null) 'systolic': r.systolic!,
      if (r.diastolic != null) 'diastolic': r.diastolic!,
      if (r.pulse != null) 'pulse': r.pulse!,
      if (r.glucose != null) 'glucose': r.glucose!,
      ...r.extra,
    };
    for (final entry in vals.entries) {
      await txn.insert(
        'local_reading_values',
        {'reading_id': r.id, 'field_key': entry.key, 'value': entry.value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> upsertUser(AppUser u) async {
    final db = await open();
    await db.insert(
      'local_users',
      {
        'id': u.id,
        'role': u.role.name,
        'name_en': u.nameEn,
        'name_km': u.nameKm,
        'phone': u.phone,
        'age': u.age,
        'conditions_en': u.conditionsEn,
        'conditions_km': u.conditionsKm,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertReading(
    Reading r, {
    required String syncStatus,
    String? localPhotoPath,
  }) async {
    final db = await open();
    await db.transaction((txn) async {
      await _insertReadingTxn(txn, r,
          syncStatus: syncStatus, localPhotoPath: localPhotoPath);
    });
  }

  Future<void> upsertReminder({
    required String patientId,
    required bool enabled,
    required int minutesAfterMidnight,
  }) async {
    final db = await open();
    await db.insert(
      'local_reminders',
      {
        'patient_id': patientId,
        'enabled': enabled ? 1 : 0,
        'minutes_after_midnight': minutesAfterMidnight,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'sync_status': 'pending',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<PendingReminderRow>> getPendingReminders() async {
    final db = await open();
    final rows = await db.query(
      'local_reminders',
      where: "sync_status != 'synced'",
      orderBy: 'updated_at ASC',
    );
    return [
      for (final row in rows)
        PendingReminderRow(
          patientId: row['patient_id'] as String,
          enabled: (row['enabled'] as int) == 1,
          minutesAfterMidnight: (row['minutes_after_midnight'] as num).toInt(),
          updatedAt: DateTime.parse(row['updated_at'] as String).toLocal(),
        ),
    ];
  }

  Future<void> markRemindersSynced(List<String> patientIds) async {
    if (patientIds.isEmpty) return;
    final db = await open();
    await db.update(
      'local_reminders',
      {'sync_status': 'synced'},
      where: 'patient_id IN (${List.filled(patientIds.length, '?').join(',')})',
      whereArgs: patientIds,
    );
  }

  Future<PendingReminderRow?> getReminder(String patientId) async {
    final db = await open();
    final rows = await db.query(
      'local_reminders',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return PendingReminderRow(
      patientId: row['patient_id'] as String,
      enabled: (row['enabled'] as int) == 1,
      minutesAfterMidnight: (row['minutes_after_midnight'] as num).toInt(),
      updatedAt: DateTime.parse(row['updated_at'] as String).toLocal(),
    );
  }

  Future<void> markReadingDeleted(String id, DateTime deletedAt) async {
    final db = await open();
    final iso = deletedAt.toUtc().toIso8601String();
    await db.update(
      'local_readings',
      {'deleted_at': iso, 'updated_at': iso, 'sync_status': 'pending_delete'},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<PendingReadingRow>> getPendingReadings() async {
    final db = await open();
    final rows = await db.query(
      'local_readings',
      where: "sync_status != 'synced'",
      orderBy: 'updated_at ASC',
    );
    if (rows.isEmpty) return const [];

    final ids = [for (final r in rows) r['id'] as String];
    final placeholders = List.filled(ids.length, '?').join(',');
    final valRows = await db.rawQuery(
      'SELECT reading_id, field_key, value FROM local_reading_values WHERE reading_id IN ($placeholders)',
      ids,
    );
    final valsByReading = <String, Map<String, double>>{};
    for (final v in valRows) {
      final rid = v['reading_id'] as String;
      valsByReading.putIfAbsent(rid, () => {})[v['field_key'] as String] =
          (v['value'] as num).toDouble();
    }

    return [
      for (final row in rows)
        PendingReadingRow(
          reading: _readingFromRow(
              row, valsByReading[row['id'] as String] ?? const {}),
          syncStatus: row['sync_status'] as String,
          localPhotoPath: row['local_photo_path'] as String?,
          deletedAt: row['deleted_at'] as String?,
        ),
    ];
  }

  Future<void> markReadingsSynced(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await open();
    await db.transaction((txn) async {
      for (final id in ids) {
        final rows = await txn.query(
          'local_readings',
          columns: ['deleted_at'],
          where: 'id = ?',
          whereArgs: [id],
        );
        if (rows.isNotEmpty && rows.first['deleted_at'] != null) {
          await txn.delete('local_readings', where: 'id = ?', whereArgs: [id]);
        } else {
          await txn.update(
            'local_readings',
            {'sync_status': 'synced'},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
      }
    });
  }

  Future<int> countPendingSync() async {
    final db = await open();
    final r1 = await db.rawQuery(
        "SELECT count(*) AS n FROM local_readings WHERE sync_status != 'synced'");
    final r2 = await db.rawQuery(
        "SELECT count(*) AS n FROM local_reminders WHERE sync_status != 'synced'");
    return ((r1.first['n'] as num?)?.toInt() ?? 0) +
        ((r2.first['n'] as num?)?.toInt() ?? 0);
  }

  Future<String?> getMeta(String key) async {
    final db = await open();
    final rows = await db.query('sync_meta',
        columns: ['value'], where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  Future<void> setMeta(String key, String value) async {
    final db = await open();
    await db.insert(
      'sync_meta',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> applyPullResponse(SyncPullData pull) async {
    final db = await open();
    await db.transaction((txn) async {
      for (final pid in pull.revokedPatientIds) {
        await _purgePatientTxn(txn, pid);
      }

      for (final u in pull.users) {
        await txn.insert(
          'local_users',
          {
            'id': u.id,
            'role': u.role.name,
            'name_en': u.nameEn,
            'name_km': u.nameKm,
            'phone': u.phone,
            'age': u.age,
            'conditions_en': u.conditionsEn,
            'conditions_km': u.conditionsKm,
            'updated_at': pull.serverTime,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final l in pull.links) {
        await txn.insert(
          'local_patient_links',
          {
            'id': l.id,
            'patient_id': l.patientId,
            'user_id': l.userId,
            'relation': l.relation.name,
            'status': l.status.name,
            'initiated_by_patient': l.initiatedByPatient ? 1 : 0,
            'created_at': l.createdAt.toUtc().toIso8601String(),
            'updated_at': pull.serverTime,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final f in pull.fields) {
        if (_builtInFieldIds.contains(f.id)) {
          continue; // the app already has these four
        }
        await txn.insert(
          'local_custom_fields',
          {
            'id': f.id,
            'name_en': f.nameEn,
            'name_km': f.nameKm,
            'unit': f.unit,
            'decimals': f.decimals,
            'min_value': f.min,
            'max_value': f.max,
            'built_in': 0,
            'active': 1,
            'updated_at': pull.serverTime,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final id in pull.deletedReadingIds) {
        await txn.delete('local_readings', where: 'id = ?', whereArgs: [id]);
      }
      for (final r in pull.readings) {
        await _insertReadingTxn(txn, r, syncStatus: 'synced');
      }

      for (final id in pull.deletedNoteIds) {
        await txn
            .delete('local_doctor_notes', where: 'id = ?', whereArgs: [id]);
      }
      for (final n in pull.notes) {
        await txn.insert(
          'local_doctor_notes',
          {
            'id': n.id,
            'patient_id': n.patientId,
            'author_id': n.authorId,
            'text': n.text,
            'created_at': n.createdAt.toUtc().toIso8601String(),
            'deleted_at': null,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final reminder in pull.reminders) {
        final local = await txn.query(
          'local_reminders',
          columns: ['updated_at', 'sync_status'],
          where: 'patient_id = ?',
          whereArgs: [reminder.patientId],
          limit: 1,
        );
        if (local.isNotEmpty &&
            local.first['sync_status'] != 'synced' &&
            (local.first['updated_at'] as String)
                    .compareTo(reminder.updatedAt.toUtc().toIso8601String()) >=
                0) {
          continue;
        }
        await txn.insert(
          'local_reminders',
          {
            'patient_id': reminder.patientId,
            'enabled': reminder.enabled ? 1 : 0,
            'minutes_after_midnight': reminder.minutesAfterMidnight,
            'updated_at': reminder.updatedAt.toUtc().toIso8601String(),
            'sync_status': 'synced',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      await txn.insert(
        'sync_meta',
        {'key': 'last_pulled_at', 'value': pull.serverTime},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<void> _purgePatientTxn(Transaction txn, String patientId) async {
    await txn.delete('local_readings',
        where: 'patient_id = ?', whereArgs: [patientId]);
    await txn.delete('local_doctor_notes',
        where: 'patient_id = ?', whereArgs: [patientId]);
    await txn.delete('local_patient_links',
        where: 'patient_id = ?', whereArgs: [patientId]);
    await txn.delete('local_reminders',
        where: 'patient_id = ?', whereArgs: [patientId]);
  }

  Future<void> purgePatient(String patientId) async {
    final db = await open();
    await db.transaction((txn) => _purgePatientTxn(txn, patientId));
  }

  Future<DataState> loadSnapshot() async {
    final db = await open();
    final userRows = await db.query('local_users');
    final linkRows =
        await db.query('local_patient_links', where: "status != 'revoked'");
    final fieldRows =
        await db.query('local_custom_fields', where: 'active = 1');
    final readingRows = await db.query(
      'local_readings',
      where: 'deleted_at IS NULL',
      orderBy: 'measured_at DESC',
    );
    final valRows = await db.query('local_reading_values');
    final noteRows = await db.query(
      'local_doctor_notes',
      where: 'deleted_at IS NULL',
      orderBy: 'created_at ASC',
    );

    final valsByReading = <String, Map<String, double>>{};
    for (final v in valRows) {
      final rid = v['reading_id'] as String;
      valsByReading.putIfAbsent(rid, () => {})[v['field_key'] as String] =
          (v['value'] as num).toDouble();
    }

    return DataState(
      version: dataVersion,
      users: [
        for (final u in userRows)
          AppUser(
            id: u['id'] as String,
            role: Role.values.firstWhere((r) => r.name == u['role'],
                orElse: () => Role.patient),
            nameEn: u['name_en'] as String,
            nameKm: u['name_km'] as String,
            phone: (u['phone'] as String?) ?? '',
            age: (u['age'] as num?)?.toInt(),
            conditionsEn: u['conditions_en'] as String?,
            conditionsKm: u['conditions_km'] as String?,
          ),
      ],
      links: [
        for (final l in linkRows)
          Link(
            id: l['id'] as String,
            patientId: l['patient_id'] as String,
            userId: l['user_id'] as String,
            relation: LinkRelation.values.firstWhere(
                (r) => r.name == l['relation'],
                orElse: () => LinkRelation.family),
            status: LinkStatus.values.firstWhere((s) => s.name == l['status'],
                orElse: () => LinkStatus.pending),
            initiatedByPatient: (l['initiated_by_patient'] as num).toInt() == 1,
            createdAt: DateTime.parse(l['created_at'] as String).toLocal(),
          ),
      ],
      fields: [
        for (final f in fieldRows)
          if (!_builtInFieldIds
              .contains(f['id'])) // an older sync stored these as extras
            CustomField(
              id: f['id'] as String,
              nameEn: f['name_en'] as String,
              nameKm: f['name_km'] as String,
              unit: f['unit'] as String,
              decimals: (f['decimals'] as num).toInt(),
              min: (f['min_value'] as num).toDouble(),
              max: (f['max_value'] as num).toDouble(),
            ),
      ],
      readings: [
        for (final r in readingRows)
          _readingFromRow(r, valsByReading[r['id'] as String] ?? const {}),
      ],
      notes: [
        for (final n in noteRows)
          DoctorNote(
            id: n['id'] as String,
            patientId: n['patient_id'] as String,
            authorId: n['author_id'] as String,
            text: n['text'] as String,
            createdAt: DateTime.parse(n['created_at'] as String).toLocal(),
          ),
      ],
    );
  }

  Reading _readingFromRow(
      Map<String, Object?> row, Map<String, double> values) {
    final extra = <String, double>{
      for (final e in values.entries)
        if (e.key != 'systolic' &&
            e.key != 'diastolic' &&
            e.key != 'pulse' &&
            e.key != 'glucose')
          e.key: e.value,
    };
    return Reading(
      id: row['id'] as String,
      patientId: row['patient_id'] as String,
      takenAt: DateTime.parse(row['measured_at'] as String).toLocal(),
      systolic: values['systolic'],
      diastolic: values['diastolic'],
      pulse: values['pulse'],
      glucose: values['glucose'],
      extra: extra,
      enteredBy: row['entered_by'] as String,
      method: EntryMethod.values.firstWhere((m) => m.name == row['method'],
          orElse: () => EntryMethod.manual),
      note: row['note'] as String?,
      photoUri: row['photo_uri'] as String?,
      updatedAt: row['updated_at'] == null
          ? null
          : DateTime.parse(row['updated_at'] as String).toLocal(),
    );
  }
}

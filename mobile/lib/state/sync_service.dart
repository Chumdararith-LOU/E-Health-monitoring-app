import '../api/api_client.dart';
import '../data/local_db.dart';
import '../data/types.dart';

class SyncResult {
  const SyncResult(
      {required this.ok, required this.snapshot, required this.pendingCount});

  final bool ok;
  final DataState snapshot;
  final int pendingCount;
}

/// Coordinates offline SQLite queue push + incremental pull with the Express/PostgreSQL API.
class SyncService {
  const SyncService({required this.api, required this.localDb});

  final ApiClient api;
  final LocalDb localDb;

  Future<SyncResult> syncNow({required String token}) async {
    try {
      final pending = await localDb.getPendingReadings();
      final pendingReminders = await localDb.getPendingReminders();
      if (pending.isNotEmpty) {
        final pushRes = await api.syncPush(
          readings: [for (final p in pending) p.toPushJson()],
          reminders: [for (final r in pendingReminders) r.toPushJson()],
          token: token,
        );
        final accepted =
            (pushRes['acceptedReadingIds'] as List<dynamic>? ?? const [])
                .map((e) => e as String)
                .toList();
        final acceptedReminders =
            (pushRes['acceptedReminderPatientIds'] as List<dynamic>? ??
                    const [])
                .map((e) => e as String)
                .toList();
        await localDb.markReadingsSynced(accepted);
        await localDb.markRemindersSynced(acceptedReminders);
      } else if (pendingReminders.isNotEmpty) {
        final pushRes = await api.syncPush(
          readings: const [],
          reminders: [for (final r in pendingReminders) r.toPushJson()],
          token: token,
        );
        final acceptedReminders =
            (pushRes['acceptedReminderPatientIds'] as List<dynamic>? ??
                    const [])
                .map((e) => e as String)
                .toList();
        await localDb.markRemindersSynced(acceptedReminders);
      }

      final since = await localDb.getMeta('last_pulled_at');
      final pull = await api.syncPull(token: token, since: since);
      await localDb.applyPullResponse(pull);

      final snapshot = await localDb.loadSnapshot();
      final remaining = await localDb.countPendingSync();
      return SyncResult(ok: true, snapshot: snapshot, pendingCount: remaining);
    } catch (_) {
      final snapshot = await localDb.loadSnapshot();
      final remaining = await localDb.countPendingSync();
      return SyncResult(ok: false, snapshot: snapshot, pendingCount: remaining);
    }
  }
}

import 'package:ehealth_mobile/data/local_db.dart';
import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fixtures.dart';

AppUser _user(String id) => AppUser(id: id, role: Role.patient, nameEn: id, nameKm: id, phone: '');

void main() {
  setUpAll(sqfliteFfiInit);

  test('the app starts with no people, links or readings of its own', () {
    final st = AppState(persist: false, enableLiveApi: false);
    expect(st.data.users, isEmpty);
    expect(st.data.links, isEmpty);
    expect(st.data.readings, isEmpty);
    expect(st.data.notes, isEmpty);
    expect(st.user, isNull);
  });

  test('LocalDb.clear forgets everything saved on the phone', () async {
    final db = LocalDb(factory: databaseFactoryFfi, dbPath: inMemoryDatabasePath);
    await db.replaceAll(makeSeed());
    await db.setMeta('last_pulled_at', '2026-12-01T00:00:00.000Z');
    expect((await db.loadSnapshot()).users, isNotEmpty);

    await db.clear();

    final empty = await db.loadSnapshot();
    expect(empty.users, isEmpty);
    expect(empty.readings, isEmpty);
    expect(await db.getMeta('last_pulled_at'), isNull);
    await db.close();
  });

  test("someone else signing in on this phone never sees the last person's data", () async {
    final db = LocalDb(factory: databaseFactoryFfi, dbPath: inMemoryDatabasePath);
    await db.replaceAll(makeSeed());
    await db.setMeta('owner_user_id', 'p1');
    final st = AppState(persist: false, enableLiveApi: false, localDb: db);
    await st.load(); // what the app does at start: the saved data belongs to p1
    expect(st.data.readings, isNotEmpty);

    st.signInWithApi(_user('someone-new'), 'jwt');
    // right away, in memory: nothing of p1's
    expect(st.data.readings, isEmpty);
    expect(st.data.users.map((u) => u.id), ['someone-new']);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    // and on the phone's database too
    final saved = await db.loadSnapshot();
    expect(saved.readings, isEmpty);
    expect(saved.users.map((u) => u.id), ['someone-new']);
    expect(await db.getMeta('owner_user_id'), 'someone-new');
    await db.close();
  });

  test('the same person signing in again keeps their saved data', () async {
    final db = LocalDb(factory: databaseFactoryFfi, dbPath: inMemoryDatabasePath);
    await db.replaceAll(makeSeed());
    await db.setMeta('owner_user_id', 'p1');
    final st = AppState(persist: false, enableLiveApi: false, localDb: db);
    await st.load();
    final before = st.data.readings.length;

    st.signInWithApi(st.userById('p1')!, 'jwt');
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(st.data.readings.length, before);
    expect((await db.loadSnapshot()).readings.length, before);
    await db.close();
  });
}

import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/screens/auth/accounts_api.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'support/fixtures.dart';
import 'package:flutter_test/flutter_test.dart';

const _token = 'AbCdEfGhIjKlMnOpQrStUvWxYz012_-9';

Link _link(String owner, LinkRelation relation) => Link(
      id: 'l-$owner',
      patientId: owner,
      userId: 'me',
      relation: relation,
      status: LinkStatus.active,
      initiatedByPatient: false,
      createdAt: DateTime(2026, 12, 1),
    );

AppUser _user(String id) => AppUser(id: id, role: Role.patient, nameEn: id, nameKm: id, phone: '');

void main() {
  test('parseShareInput takes digits, a token or a pasted link, and nothing else', () {
    expect(parseShareInput(' 246 810 '), '246810');
    expect(parseShareInput('២៤៦៨១០'), '246810');
    expect(parseShareInput(_token), _token);
    expect(parseShareInput(shareLink(_token)), _token);
    expect(parseShareInput('my link:\nhttp://192.168.1.5:3000/share/$_token\nthanks'), _token);
    expect(parseShareInput('12345'), isNull);
    expect(parseShareInput('${_token}x'), isNull);
    expect(parseShareInput('https://example.com/other/$_token'), isNull);
  });

  test('people who share with me appear after me, with their permission', () async {
    final st = AppState(persist: false, enableLiveApi: false, initialData: makeSeed());
    st.signInWithApi(_user('me'), 'jwt');
    await st.setSharedWithMe(
      [_user('viewer-only'), _user('can-add')],
      [_link('viewer-only', LinkRelation.family), _link('can-add', LinkRelation.caretaker)],
    );

    expect(st.patients.first.id, 'me');
    expect(st.patient?.id, 'me'); // Record stays on my own account
    expect(st.canView('viewer-only'), isTrue);
    expect(st.canRecord('viewer-only'), isFalse);
    expect(st.canRecord('can-add'), isTrue);
    expect(st.canView('stranger'), isFalse);

    // removed on the server → gone here too
    await st.setSharedWithMe([], []);
    expect(st.canView('can-add'), isFalse);
    expect(st.patients.map((p) => p.id), ['me']);
  });
}

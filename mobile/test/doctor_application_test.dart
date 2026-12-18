import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ehealth_mobile/api/api_client.dart';
import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/l10n/en.dart';
import 'package:ehealth_mobile/l10n/strings.dart';
import 'package:ehealth_mobile/screens/auth/accounts_api.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'support/fixtures.dart';
import 'package:flutter_test/flutter_test.dart';

final _jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, ...utf8.encode('licence photo')]);

AppUser _user(String id, Role role) => AppUser(id: id, role: role, nameEn: id, nameKm: id, phone: '');

/// A stand-in server on this PC that records the one request it gets.
Future<(HttpServer, Future<Map<String, Object?>>)> _server({int status = 201, String reply = ''}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final seen = Completer<Map<String, Object?>>();
  server.listen((request) async {
    final body = await request.fold<List<int>>([], (all, chunk) => all..addAll(chunk));
    seen.complete({
      'method': request.method,
      'path': request.uri.path,
      'licenseNo': request.uri.queryParameters['licenseNo'],
      'auth': request.headers.value('authorization'),
      'type': request.headers.contentType?.mimeType,
      'body': body,
    });
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(reply);
    await request.response.close();
  });
  return (server, seen.future);
}

void main() {
  test('detectDocumentMime reads the first bytes, not the name', () {
    expect(detectDocumentMime(_jpeg), 'image/jpeg');
    expect(detectDocumentMime(Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1])), 'image/png');
    expect(detectDocumentMime(Uint8List.fromList(utf8.encode('%PDF-1.7'))), 'application/pdf');
    expect(detectDocumentMime(Uint8List.fromList(utf8.encode('<html>'))), isNull);
    expect(detectDocumentMime(Uint8List(0)), isNull);
  });

  test('applyAsDoctor sends the file as the body with its type, the licence number and the login', () async {
    final (server, seen) = await _server(
      reply: jsonEncode({
        'id': 'a1',
        'status': 'pending',
        'licenseNo': 'KH-777',
        'createdAt': '2026-12-18T00:00:00.000Z',
        'reviewedAt': null,
        'rejectReason': null,
      }),
    );
    addTearDown(() => server.close(force: true));
    final api = ApiClient(baseUrl: 'http://127.0.0.1:${server.port}/api/v1');

    final application = await api.applyAsDoctor('jwt-1', licenseNo: 'KH-777', bytes: _jpeg, mime: 'image/jpeg');

    final request = await seen;
    expect(request['method'], 'POST');
    expect(request['path'], '/api/v1/doctor-applications');
    expect(request['licenseNo'], 'KH-777');
    expect(request['auth'], 'Bearer jwt-1');
    expect(request['type'], 'image/jpeg');
    expect(request['body'], _jpeg);
    expect(application.pending, isTrue);
    expect(application.licenseNo, 'KH-777');
  });

  test('applyAsDoctor turns a refusal into the error the screens translate', () async {
    final (server, _) = await _server(
      status: 409,
      reply: jsonEncode({
        'error': {'code': 'application_pending', 'messageKey': 'errors.application_pending'},
      }),
    );
    addTearDown(() => server.close(force: true));
    final api = ApiClient(baseUrl: 'http://127.0.0.1:${server.port}/api/v1');

    final error = await api
        .applyAsDoctor('jwt', licenseNo: 'KH-1', bytes: _jpeg, mime: 'image/jpeg')
        .then<Object>((_) => 'no error', onError: (Object e) => e);

    expect(error, isA<ApiClientException>());
    expect((error as ApiClientException).code, 'application_pending');
    expect(accountErrorText(I18n(Lang.en, Numerals.western), error), en['docErrPending']);
  });

  test('applyAsDoctor says "offline" when there is no server', () async {
    final api = ApiClient(baseUrl: 'http://127.0.0.1:1/api/v1');
    final error = await api
        .applyAsDoctor('jwt', licenseNo: 'KH-1', bytes: _jpeg, mime: 'image/jpeg')
        .then<Object>((_) => 'no error', onError: (Object e) => e);
    expect(isOffline(error), isTrue);
  });

  test('error texts for a file that is too big and a file of the wrong type', () {
    final i18n = I18n(Lang.en, Numerals.western);
    const big = ApiClientException(status: 413, code: 'bad_request', messageKey: 'errors.bad_request');
    const wrong = ApiClientException(status: 400, code: 'unsupported_document', messageKey: 'errors.unsupported_document');
    expect(accountErrorText(i18n, big), en['docErrTooBig']);
    expect(accountErrorText(i18n, wrong), en['docErrFile']);
  });

  test('signing in again after approval makes the person a doctor here too, and back', () {
    final st = AppState(persist: false, enableLiveApi: false, initialData: makeSeed());
    st.signInWithApi(_user('me', Role.patient), 'jwt');
    expect(st.user?.role, Role.patient);

    st.signOut();
    st.signInWithApi(_user('me', Role.doctor), 'jwt'); // approved in the meantime
    expect(st.user?.role, Role.doctor);

    st.signOut();
    st.signInWithApi(_user('me', Role.patient), 'jwt'); // doctor status removed
    expect(st.user?.role, Role.patient);
  });

  test('setUserRole changes one person and leaves others alone', () {
    final st = AppState(persist: false, enableLiveApi: false, initialData: makeSeed());
    final seeded = st.data.users.firstWhere((u) => u.role == Role.caretaker);
    st.setUserRole(seeded.id, Role.doctor);
    expect(st.userById(seeded.id)?.role, Role.doctor);
    st.setUserRole('nobody', Role.doctor); // unknown: nothing happens
  });
}

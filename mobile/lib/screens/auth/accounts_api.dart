// Accounts API calls for the sign-in, register, verify and reset screens (Owner: Phayuk).
// An extension on the shared ApiClient, so api/api_client.dart stays untouched.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../api/api_client.dart';
import '../../data/types.dart';
import '../../l10n/strings.dart';

/// The user returned by the accounts routes (`UserDto` in packages/types).
class AccountUser {
  const AccountUser({
    required this.id,
    required this.role,
    required this.nameEn,
    required this.nameKm,
    required this.email,
    required this.phone,
    required this.emailVerified,
  });

  final String id;
  final Role role;
  final String nameEn;
  final String nameKm;
  final String? email;
  final String? phone;
  final bool emailVerified;

  factory AccountUser.fromJson(Map<String, dynamic> json) => AccountUser(
        id: json['id'] as String,
        role: Role.values.firstWhere((r) => r.name == json['role'], orElse: () => Role.patient),
        nameEn: json['nameEn'] as String,
        nameKm: json['nameKm'] as String,
        email: json['email'] as String?,
        phone: json['phone'] as String?,
        emailVerified: json['emailVerified'] as bool? ?? false,
      );

  /// The shape the rest of the app uses for people.
  AppUser toAppUser() => AppUser(
        id: id,
        role: role,
        nameEn: nameEn,
        nameKm: nameKm,
        phone: phone ?? email ?? '',
      );
}

class AccountSession {
  const AccountSession({required this.token, required this.user});

  final String token;
  final AccountUser user;

  factory AccountSession.fromJson(Map<String, dynamic> json) => AccountSession(
        token: json['token'] as String,
        user: AccountUser.fromJson(json['user'] as Map<String, dynamic>),
      );
}

/// One side of a sharing link (`SharingLinkDto`): the link plus the person on the other end.
class SharingLink {
  const SharingLink({
    required this.id,
    required this.write,
    required this.pending,
    required this.createdAt,
    required this.personId,
    required this.nameEn,
    required this.nameKm,
    this.email,
    this.phone,
  });

  final String id;
  final bool write;
  final bool pending;
  final DateTime createdAt;
  final String personId;
  final String nameEn;
  final String nameKm;
  final String? email;
  final String? phone;

  factory SharingLink.fromJson(Map<String, dynamic> json) {
    final person = json['person'] as Map<String, dynamic>;
    return SharingLink(
      id: json['id'] as String,
      write: json['permission'] == 'write',
      pending: json['status'] == 'pending',
      createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
      personId: person['id'] as String,
      nameEn: person['nameEn'] as String,
      nameKm: person['nameKm'] as String,
      email: person['email'] as String?,
      phone: person['phone'] as String?,
    );
  }

  String get contact => phone ?? email ?? '';
}

class SharingList {
  const SharingList({required this.sharedByMe, required this.sharedWithMe});

  final List<SharingLink> sharedByMe;
  final List<SharingLink> sharedWithMe;

  factory SharingList.fromJson(Map<String, dynamic> json) {
    List<SharingLink> read(String key) =>
        [for (final l in json[key] as List<dynamic>) SharingLink.fromJson(l as Map<String, dynamic>)];
    return SharingList(sharedByMe: read('sharedByMe'), sharedWithMe: read('sharedWithMe'));
  }
}

class SharingCode {
  const SharingCode({required this.code, required this.expiresAt});

  final String code;
  final DateTime expiresAt;

  factory SharingCode.fromJson(Map<String, dynamic> json) => SharingCode(
        code: json['code'] as String,
        expiresAt: DateTime.parse(json['expiresAt'] as String).toLocal(),
      );
}

/// Where share links point. Nothing has to be hosted there yet: the app reads the token from
/// the pasted text.
const shareBaseUrl =
    String.fromEnvironment('SHARE_BASE_URL', defaultValue: 'https://ehealth.kongvong.com');

String shareLink(String token) => '$shareBaseUrl/share/$token';

/// Accepts what people scan, type or paste: 6 digits, a link token, or a message containing a
/// share link. Returns the code to send to the API, or null.
String? parseShareInput(String raw) {
  final text = fromKhmerDigits(raw).trim();
  final link = RegExp(r'/share/([A-Za-z0-9_-]{32})(?![A-Za-z0-9_-])').firstMatch(text);
  if (link != null) return link[1];
  if (RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(text)) return text;
  final digits = text.replaceAll(RegExp(r'\s'), '');
  return RegExp(r'^\d{6}$').hasMatch(digits) ? digits : null;
}

const maxDocumentBytes = 5 * 1024 * 1024;

/// What a file really is, from its first bytes. The server checks the same way.
String? detectDocumentMime(Uint8List bytes) {
  bool starts(List<int> head) => bytes.length >= head.length && [for (var i = 0; i < head.length; i++) bytes[i] == head[i]].every((x) => x);
  if (starts([0xff, 0xd8, 0xff])) return 'image/jpeg';
  if (starts([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) return 'image/png';
  if (starts([0x25, 0x50, 0x44, 0x46, 0x2d])) return 'application/pdf';
  return null;
}

/// My latest request to become a doctor (`DoctorApplicationDto`).
class DoctorApplication {
  const DoctorApplication({required this.status, required this.licenseNo, this.rejectReason});

  final String status; // pending | approved | rejected
  final String licenseNo;
  final String? rejectReason;

  bool get pending => status == 'pending';
  bool get rejected => status == 'rejected';

  factory DoctorApplication.fromJson(Map<String, dynamic> json) => DoctorApplication(
        status: json['status'] as String,
        licenseNo: json['licenseNo'] as String,
        rejectReason: json['rejectReason'] as String?,
      );
}

extension DoctorApi on ApiClient {
  /// `GET /auth/me`.
  Future<AccountUser> me(String token) async =>
      AccountUser.fromJson(await requestJson('GET', '/auth/me', token: token));

  /// `GET /doctor-applications/mine`. Null when I never applied.
  Future<DoctorApplication?> myDoctorApplication(String token) async {
    final json = await requestJson('GET', '/doctor-applications/mine', token: token);
    final application = json['application'];
    return application is Map<String, dynamic> ? DoctorApplication.fromJson(application) : null;
  }

  /// `POST /doctor-applications`: the photo or PDF goes as the body. The shared client only
  /// sends JSON text, so this opens its own request.
  Future<DoctorApplication> applyAsDoctor(
    String token, {
    required String licenseNo,
    required Uint8List bytes,
    required String mime,
  }) async {
    final uri = Uri.parse('$baseUrl/doctor-applications').replace(queryParameters: {'licenseNo': licenseNo});
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 10));
      req.headers
        ..set('Authorization', 'Bearer $token')
        ..set('Accept', 'application/json')
        ..contentType = ContentType.parse(mime);
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close().timeout(const Duration(seconds: 60));
      final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        var code = 'http_error';
        var messageKey = 'errors.internal_error';
        try {
          final error = (jsonDecode(text) as Map<String, dynamic>)['error'] as Map<String, dynamic>;
          code = (error['code'] as String?) ?? code;
          messageKey = (error['messageKey'] as String?) ?? messageKey;
        } catch (_) {
          // not JSON: keep the generic error
        }
        throw ApiClientException(status: res.statusCode, code: code, messageKey: messageKey);
      }
      return DoctorApplication.fromJson(jsonDecode(text) as Map<String, dynamic>);
    } on ApiClientException {
      rethrow;
    } catch (_) {
      throw const ApiClientException(status: 0, code: 'network_error', messageKey: 'errors.network');
    } finally {
      client.close(force: true);
    }
  }
}

/// One row of `GET /overview` (`OverviewPersonDto`): me, or someone who shares with me.
class OverviewPerson {
  const OverviewPerson({
    required this.id,
    required this.nameEn,
    required this.nameKm,
    required this.isMe,
    required this.permission,
    required this.latest,
    required this.recordedToday,
    required this.outOfRange7,
    required this.missedDays7,
    required this.needsAttention,
    this.age,
    this.conditionsEn,
    this.conditionsKm,
    this.latestAt,
  });

  final String id;
  final String nameEn;
  final String nameKm;
  final int? age;
  final String? conditionsEn;
  final String? conditionsKm;
  final bool isMe;
  final String permission; // self | read | write
  final DateTime? latestAt;
  final Map<String, double> latest;
  final bool recordedToday;
  final int outOfRange7;
  final int missedDays7;
  final bool needsAttention;

  bool get canWrite => permission == 'self' || permission == 'write';

  factory OverviewPerson.fromJson(Map<String, dynamic> json) {
    final person = json['person'] as Map<String, dynamic>;
    final latest = json['latest'] as Map<String, dynamic>?;
    return OverviewPerson(
      id: person['id'] as String,
      nameEn: person['nameEn'] as String,
      nameKm: person['nameKm'] as String,
      age: (person['age'] as num?)?.toInt(),
      conditionsEn: person['conditionsEn'] as String?,
      conditionsKm: person['conditionsKm'] as String?,
      isMe: json['isMe'] as bool,
      permission: json['permission'] as String,
      latestAt: latest == null ? null : DateTime.parse(latest['measuredAt'] as String).toLocal(),
      latest: {
        for (final e in ((latest?['values'] as Map<String, dynamic>?) ?? const {}).entries) e.key: (e.value as num).toDouble(),
      },
      recordedToday: json['recordedToday'] as bool,
      outOfRange7: (json['outOfRange7'] as num).toInt(),
      missedDays7: (json['missedDays7'] as num).toInt(),
      needsAttention: json['needsAttention'] as bool,
    );
  }

  /// Saved on the phone so Home has something to show before the server answers.
  Map<String, Object?> toJson() => {
        'person': {
          'id': id,
          'nameEn': nameEn,
          'nameKm': nameKm,
          'age': age,
          'conditionsEn': conditionsEn,
          'conditionsKm': conditionsKm,
        },
        'isMe': isMe,
        'permission': permission,
        'latest': latestAt == null ? null : {'measuredAt': latestAt!.toUtc().toIso8601String(), 'values': latest},
        'recordedToday': recordedToday,
        'outOfRange7': outOfRange7,
        'missedDays7': missedDays7,
        'needsAttention': needsAttention,
      };

  AppUser toAppUser() => AppUser(
        id: id,
        role: Role.patient,
        nameEn: nameEn,
        nameKm: nameKm,
        phone: '',
        age: age,
        conditionsEn: conditionsEn,
        conditionsKm: conditionsKm,
      );
}

extension OverviewApi on ApiClient {
  /// `GET /overview`: me and the people who share with me.
  Future<List<OverviewPerson>> overview(String token) async {
    final json = await requestJson('GET', '/overview', token: token);
    return [for (final p in json['people'] as List<dynamic>) OverviewPerson.fromJson(p as Map<String, dynamic>)];
  }
}

extension SharingApi on ApiClient {
  Future<SharingList> sharing(String token) async =>
      SharingList.fromJson(await requestJson('GET', '/sharing', token: token));

  /// [link] false: 6 digits for 10 minutes. True: a link token for 24 hours.
  Future<SharingCode> createSharingCode(String token, {bool link = false}) async => SharingCode.fromJson(
        await requestJson('POST', '/sharing/codes', token: token, body: {'kind': link ? 'link' : 'code'}),
      );

  Future<void> requestSharing(String token, String code) async {
    await requestJson('POST', '/sharing/requests', token: token, body: {'code': code});
  }

  Future<void> approveSharing(String token, String linkId, {required bool write}) async {
    await requestJson('POST', '/sharing/links/$linkId/approve',
        token: token, body: {'permission': write ? 'write' : 'read'});
  }

  Future<void> setSharingPermission(String token, String linkId, {required bool write}) async {
    await requestJson('PATCH', '/sharing/links/$linkId',
        token: token, body: {'permission': write ? 'write' : 'read'});
  }

  Future<void> removeSharing(String token, String linkId) async {
    await requestJson('DELETE', '/sharing/links/$linkId', token: token);
  }
}

extension AccountsApi on ApiClient {
  /// `POST /auth/login`. [identifier] is an email or a phone number.
  Future<AccountSession> login(String identifier, String password) async => AccountSession.fromJson(
        await requestJson('POST', '/auth/login', body: {'identifier': identifier, 'password': password}),
      );

  /// `POST /auth/register`. The API emails a verification code.
  Future<AccountSession> register({
    required Role role,
    String? nameKm,
    String? nameEn,
    required String email,
    String? phone,
    required String password,
  }) async =>
      AccountSession.fromJson(
        await requestJson('POST', '/auth/register', body: {
          'role': role.name,
          if (nameKm != null) 'nameKm': nameKm,
          if (nameEn != null) 'nameEn': nameEn,
          'email': email,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
          'password': password,
        }),
      );

  /// `POST /auth/verify-email/send`: a new code to the signed-in user's email.
  Future<void> sendVerificationCode(String token) async {
    await requestJson('POST', '/auth/verify-email/send', token: token);
  }

  /// `POST /auth/verify-email/confirm`.
  Future<AccountUser> confirmEmail(String token, String code) async => AccountUser.fromJson(
        await requestJson('POST', '/auth/verify-email/confirm', token: token, body: {'code': code}),
      );

  /// `POST /auth/password/forgot`. Always succeeds, whether or not the email has an account.
  Future<void> forgotPassword(String email) async {
    await requestJson('POST', '/auth/password/forgot', body: {'email': email});
  }

  /// `POST /auth/password/reset`.
  Future<void> resetPassword(String email, String code, String newPassword) async {
    await requestJson('POST', '/auth/password/reset',
        body: {'email': email, 'code': code, 'newPassword': newPassword});
  }
}

/// Error text for the accounts routes. Other errors use the shared API error texts.
String accountErrorText(I18n i18n, Object error) {
  if (error is! ApiClientException) return i18n.apiError('errors.internal_error');
  if (error.status == 413) return i18n.t('docErrTooBig');
  final key = switch (error.code) {
    'invalid_credentials' => 'acctErrInvalidCredentials',
    'invalid_code' => 'acctErrInvalidCode',
    'email_taken' => 'acctErrEmailTaken',
    'phone_taken' => 'acctErrPhoneTaken',
    'too_many_requests' => 'acctErrTooMany',
    'code_cooldown' => 'acctErrCooldown',
    'mail_failed' => 'acctErrMailFailed',
    'unsupported_document' => 'docErrFile',
    'application_pending' => 'docErrPending',
    'already_doctor' => 'docErrAlready',
    'own_code' => 'shrErrOwnCode',
    'already_linked' => 'shrErrAlready',
    'account_suspended' => 'shrErrSuspended',
    _ => null,
  };
  return key != null ? i18n.t(key) : i18n.apiError(error.messageKey);
}

bool isOffline(Object error) => error is ApiClientException && error.status == 0;

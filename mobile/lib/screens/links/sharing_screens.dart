// US-03 data sharing against the API. Module: accounts.
//   SharingScreen     who sees my data, who shares with me, requests to approve
//   ShowCodeScreen    my QR code + 6 digits, or a link to send
//   AddPersonScreen   scan / type / paste someone else's code
//   SharedPersonScreen their readings (and adding one, with write permission)

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/types.dart';
import '../../l10n/strings.dart';
import '../../state/app_state.dart';
import '../../widgets/widgets.dart';
import '../auth/accounts_api.dart';
import '../history/reading_detail_screen.dart';
import '../record/reading_form_screen.dart';
import '../shell.dart';

String _name(I18n i18n, SharingLink l) => i18n.isKm ? l.nameKm : l.nameEn;

/// Hands the people who share with me to the app state, so their readings can be shown.
Future<void> _remember(AppState st, List<SharingLink> withMe) {
  final active = withMe.where((l) => !l.pending).toList();
  return st.setSharedWithMe(
    [
      for (final l in active)
        AppUser(id: l.personId, role: Role.patient, nameEn: l.nameEn, nameKm: l.nameKm, phone: l.contact),
    ],
    [
      for (final l in active)
        Link(
          id: l.id,
          patientId: l.personId,
          userId: st.userId!,
          relation: l.write ? LinkRelation.caretaker : LinkRelation.family,
          status: LinkStatus.active,
          initiatedByPatient: false,
          createdAt: l.createdAt,
        ),
    ],
  );
}

/// Loads `GET /sharing` and keeps it fresh: after every change, and every [every] if given.
mixin _SharingData<T extends StatefulWidget> on State<T> {
  SharingList? list;
  String? error;
  bool busy = false;
  Timer? _timer;

  void startLoading({Duration? every}) {
    WidgetsBinding.instance.addPostFrameCallback((_) => load());
    if (every != null) _timer = Timer.periodic(every, (_) => load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (!mounted) return;
    final st = AppScope.read(context);
    final token = st.token;
    if (token == null) return;
    try {
      final next = await st.api.sharing(token);
      if (!mounted) return;
      setState(() {
        list = next;
        error = null;
      });
      await _remember(st, next.sharedWithMe);
    } catch (e) {
      if (mounted) setState(() => error = accountErrorText(st.i18n, e));
    }
  }

  Future<void> act(Future<void> Function(String token) action) async {
    final st = AppScope.read(context);
    final token = st.token;
    if (token == null || busy) return;
    setState(() => busy = true);
    try {
      await action(token);
      await load();
    } catch (e) {
      if (mounted) setState(() => error = accountErrorText(st.i18n, e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Someone asking to see my data: approve with a permission, or decline.
  Widget requestCard(SharingLink link) {
    final st = AppScope.read(context);
    final i18n = st.i18n;
    final t = i18n.t;
    return AppCard(tone: CardTone.low, children: [
      AppText(_name(i18n, link), weight: W.semibold),
      AppText(link.contact, variant: TextVariant.caption, color: C.textMuted),
      AppButton(
        label: t('shrApproveRead'),
        icon: Mdi.check,
        disabled: busy,
        onPressed: () => act((token) => st.api.approveSharing(token, link.id, write: false)),
      ),
      AppButton(
        label: t('shrApproveWrite'),
        variant: BtnVariant.secondary,
        disabled: busy,
        onPressed: () => act((token) => st.api.approveSharing(token, link.id, write: true)),
      ),
      AppButton(
        label: t('shrDecline'),
        variant: BtnVariant.dangerGhost,
        disabled: busy,
        onPressed: () => act((token) => st.api.removeSharing(token, link.id)),
      ),
    ]);
  }
}

class SharingScreen extends StatefulWidget {
  const SharingScreen({super.key});

  @override
  State<SharingScreen> createState() => _SharingScreenState();
}

class _SharingScreenState extends State<SharingScreen> with _SharingData {
  @override
  void initState() {
    super.initState();
    startLoading(every: const Duration(seconds: 10));
  }

  Future<void> _confirmRemove(SharingLink link, String label) async {
    final st = AppScope.read(context);
    final t = st.i18n.t;
    final answer = await ask(
      context,
      title: t('shrRemoveAsk', {'name': _name(st.i18n, link)}),
      icon: Mdi.accountRemoveOutline,
      iconColor: C.danger,
      buttons: [DialogBtn('remove', label, BtnVariant.danger), DialogBtn('cancel', t('cancel'))],
    );
    if (answer == 'remove' && mounted) await act((token) => st.api.removeSharing(token, link.id));
  }

  Future<void> _open(Widget page) async {
    await push(context, page);
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final i18n = st.i18n;
    final t = i18n.t;
    final mine = list?.sharedByMe ?? const <SharingLink>[];
    final theirs = list?.sharedWithMe ?? const <SharingLink>[];

    return StackPage(
      title: t('shrTitle'),
      child: AppScreen(
        footer: [
          AppButton(icon: Mdi.shareVariant, label: t('shrShareMine'), onPressed: () => _open(const ShowCodeScreen())),
          AppButton(
            icon: Mdi.accountPlus,
            label: t('shrAdd'),
            variant: BtnVariant.secondary,
            onPressed: () => _open(const AddPersonScreen()),
          ),
        ],
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: InfoButton(title: t('shrTitle'), body: t('shrHint')),
          ),
          if (error != null) AppBanner(kind: BannerKind.error, text: error!),
          if (mine.any((l) => l.pending)) ...[
            SectionTitle(t('shrRequests')),
            for (final l in mine.where((l) => l.pending)) requestCard(l),
          ],
          SectionTitle(t('shrSeesMine')),
          if (mine.every((l) => l.pending)) AppText(t('shrNobody'), color: C.textMuted),
          for (final l in mine.where((l) => !l.pending))
            AppCard(children: [
              AppText(_name(i18n, l), weight: W.semibold),
              AppText('${t(l.write ? 'shrWrite' : 'shrRead')} · ${l.contact}',
                  variant: TextVariant.caption, color: C.textMuted),
              AppButton(
                compact: true,
                variant: BtnVariant.secondary,
                label: t(l.write ? 'shrViewOnly' : 'shrAllowAdd'),
                disabled: busy,
                onPressed: () => act((token) => st.api.setSharingPermission(token, l.id, write: !l.write)),
              ),
              AppButton(
                compact: true,
                variant: BtnVariant.dangerGhost,
                label: t('shrRemove'),
                disabled: busy,
                onPressed: () => _confirmRemove(l, t('shrRemove')),
              ),
            ]),
          SectionTitle(t('shrISee')),
          if (theirs.isEmpty) AppText(t('shrNobody'), color: C.textMuted),
          for (final l in theirs)
            AppCard(children: [
              ListRow(
                icon: l.pending ? Mdi.timerSand : Mdi.accountCircle,
                iconColor: l.pending ? C.low : C.primary,
                title: _name(i18n, l),
                subtitle: t(l.pending ? 'shrPending' : (l.write ? 'shrWrite' : 'shrRead')),
                onTap: l.pending ? null : () => _open(SharedPersonScreen(ownerId: l.personId)),
              ),
              AppButton(
                compact: true,
                variant: BtnVariant.dangerGhost,
                label: t(l.pending ? 'cancel' : 'shrLeave'),
                disabled: busy,
                onPressed: () => _confirmRemove(l, t(l.pending ? 'cancel' : 'shrLeave')),
              ),
            ]),
        ],
      ),
    );
  }
}

class ShowCodeScreen extends StatefulWidget {
  const ShowCodeScreen({super.key});

  @override
  State<ShowCodeScreen> createState() => _ShowCodeScreenState();
}

class _ShowCodeScreenState extends State<ShowCodeScreen> with _SharingData {
  SharingCode? _code;

  @override
  void initState() {
    super.initState();
    // look often: the other person is usually standing right there
    startLoading(every: const Duration(seconds: 3));
    WidgetsBinding.instance.addPostFrameCallback((_) => _newCode());
  }

  Future<void> _newCode() => act((token) async {
        final next = await AppScope.read(context).api.createSharingCode(token);
        if (mounted) setState(() => _code = next);
      });

  Future<void> _sendLink() => act((token) async {
        final st = AppScope.read(context);
        final link = await st.api.createSharingCode(token, link: true);
        await SharePlus.instance.share(ShareParams(text: st.i18n.t('shrLinkMessage', {'link': shareLink(link.code)})));
      });

  @override
  Widget build(BuildContext context) {
    final i18n = AppScope.of(context).i18n;
    final t = i18n.t;
    final code = _code;
    final requests = list?.sharedByMe.where((l) => l.pending).toList() ?? const <SharingLink>[];

    return StackPage(
      title: t('shrShareMine'),
      child: AppScreen(children: [
        if (error != null) AppBanner(kind: BannerKind.error, text: error!),
        for (final l in requests) requestCard(l),
        if (code != null)
          AppCard(crossAxisAlignment: CrossAxisAlignment.center, children: [
            // white behind the QR so it scans in every theme
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(Sp.sm),
              child: QrImageView(data: code.code, size: 220),
            ),
            AppText(code.code, variant: TextVariant.title, weight: W.bold),
            AppText(t('shrScanHint'), variant: TextVariant.label, align: TextAlign.center),
          ]),
        AppButton(icon: Mdi.shareVariant, label: t('shrSendLink'), disabled: busy, onPressed: _sendLink),
        AppButton(
          icon: Mdi.refresh,
          label: t('shrNewCode'),
          variant: BtnVariant.ghost,
          disabled: busy,
          onPressed: _newCode,
        ),
      ]),
    );
  }
}

class AddPersonScreen extends StatefulWidget {
  const AddPersonScreen({super.key});

  @override
  State<AddPersonScreen> createState() => _AddPersonScreenState();
}

class _AddPersonScreenState extends State<AddPersonScreen> {
  final _input = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final scanned = await push<String>(context, const ScanScreen());
    if (scanned != null && mounted) {
      _input.text = scanned;
      await _send();
    }
  }

  Future<void> _send() async {
    final st = AppScope.read(context);
    final token = st.token;
    if (token == null || _busy) return;
    final code = parseShareInput(_input.text);
    if (code == null) return setState(() => _error = st.i18n.t('shrErrInput'));
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await st.api.requestSharing(token, code);
      if (!mounted) return;
      showToast(context, st.i18n.t('shrSent'));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = accountErrorText(st.i18n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppScope.of(context).i18n.t;
    return StackPage(
      title: t('shrAdd'),
      child: AppScreen(children: [
        AppButton(icon: Mdi.camera, label: t('shrScan'), onPressed: _scan),
        AppField(
          label: t('shrPaste'),
          controller: _input,
          error: _error,
          onSubmitted: (_) => _send(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        AppButton(label: t('shrSend'), variant: BtnVariant.secondary, loading: _busy, onPressed: _send),
      ]),
    );
  }
}

/// Camera that closes with the first E-Health sharing code it sees.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _done = false;

  void _onDetect(BarcodeCapture capture) {
    if (_done || !mounted) return;
    for (final barcode in capture.barcodes) {
      final code = parseShareInput(barcode.rawValue ?? '');
      if (code != null) {
        _done = true;
        Navigator.of(context).pop(code);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppScope.of(context).i18n.t;
    return StackPage(title: t('shrScan'), child: MobileScanner(onDetect: _onDetect));
  }
}

/// Someone else's readings. It never changes which account "Record" writes to: adding a
/// reading here names the person explicitly.
class SharedPersonScreen extends StatelessWidget {
  const SharedPersonScreen({super.key, required this.ownerId});
  final String ownerId;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final i18n = st.i18n;
    final t = i18n.t;
    final owner = st.userById(ownerId);
    final readings = st.readingsOf(ownerId);
    return StackPage(
      title: owner == null ? '' : i18n.name(owner),
      child: AppScreen(
        footer: [
          if (owner != null && st.canRecord(ownerId))
            AppButton(
              icon: Mdi.plus,
              label: t('shrAddReading', {'name': i18n.name(owner)}),
              onPressed: () => push(context, ReadingFormScreen(patientId: ownerId)),
            ),
        ],
        children: [
          if (readings.isEmpty)
            AppText(t('shrNoReadings'), color: C.textMuted)
          else
            AppCard(padding: EdgeInsets.zero, children: [
              for (final r in readings.take(60))
                ReadingRow(r, onTap: () => push(context, ReadingDetailScreen(id: r.id))),
            ]),
        ],
      ),
    );
  }
}

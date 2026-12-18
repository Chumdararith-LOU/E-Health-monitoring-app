import type { AdminDoctorApplicationDto } from '@ehealth/types';
import { useCallback, useEffect, useState } from 'react';
import { useApp } from '../../store/AppStore';
import { Modal, useFeedback } from '../../ui/Feedback';
import { Avatar, Banner, Button, Card, Chip, Empty, Field, PageHeader } from '../../ui/Kit';
import {
  type ApplicationStatus,
  accountErrorText,
  apiApplicationDocument,
  apiApproveApplication,
  apiDoctorApplications,
  apiRejectApplication,
} from '../accountsApi';

const STATUSES: ApplicationStatus[] = ['pending', 'approved', 'rejected'];
const STATUS_LABEL = {
  pending: 'docPending',
  approved: 'docApproved',
  rejected: 'docRejected',
} as const;

/** Admin: review the licence of someone who wants to be a doctor. */
export function DoctorApplicationsPage() {
  const { i18n, token } = useApp();
  const { toast } = useFeedback();
  const { t } = i18n;
  const [status, setStatus] = useState<ApplicationStatus>('pending');
  const [list, setList] = useState<AdminDoctorApplicationDto[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [viewing, setViewing] = useState<{ app: AdminDoctorApplicationDto; url: string } | null>(
    null,
  );
  const [rejecting, setRejecting] = useState<AdminDoctorApplicationDto | null>(null);
  const [reason, setReason] = useState('');
  const [reasonError, setReasonError] = useState(false);
  const [busy, setBusy] = useState(false);

  const fail = useCallback((err: unknown) => setError(accountErrorText(i18n, err)), [i18n]);

  const load = useCallback(async () => {
    if (!token) return;
    try {
      setList((await apiDoctorApplications(status, token)).applications);
      setError(null);
    } catch (err) {
      fail(err);
    }
  }, [token, status, fail]);

  useEffect(() => {
    setList(null);
    void load();
  }, [load]);

  // the blob URL holds the file in memory until it is let go
  useEffect(
    () => () => {
      if (viewing) URL.revokeObjectURL(viewing.url);
    },
    [viewing],
  );

  const view = async (app: AdminDoctorApplicationDto) => {
    if (!token) return;
    try {
      const blob = await apiApplicationDocument(app.id, token);
      setViewing({ app, url: URL.createObjectURL(blob) });
    } catch (err) {
      fail(err);
    }
  };

  const approve = async (app: AdminDoctorApplicationDto) => {
    if (!token || busy) return;
    setBusy(true);
    try {
      await apiApproveApplication(app.id, token);
      setViewing(null);
      toast({ message: t('docApprovedDone', { name: i18n.name(app.applicant) }) });
      await load();
    } catch (err) {
      fail(err);
    } finally {
      setBusy(false);
    }
  };

  const reject = async () => {
    if (!token || !rejecting || busy) return;
    if (!reason.trim()) return setReasonError(true);
    setBusy(true);
    try {
      await apiRejectApplication(rejecting.id, reason.trim(), token);
      toast({ message: t('docRejectedDone', { name: i18n.name(rejecting.applicant) }) });
      setRejecting(null);
      setReason('');
      await load();
    } catch (err) {
      fail(err);
    } finally {
      setBusy(false);
    }
  };

  const startReject = (app: AdminDoctorApplicationDto) => {
    setViewing(null);
    setReason('');
    setReasonError(false);
    setRejecting(app);
  };

  const size = (bytes: number) =>
    bytes < 1024 * 1024
      ? `${i18n.num(Math.max(1, Math.round(bytes / 1024)))} KB`
      : `${i18n.num(Math.round(bytes / 104857.6) / 10)} MB`;
  const kind = (mime: string) =>
    mime === 'application/pdf' ? 'PDF' : mime.replace('image/', '').toUpperCase();

  if (!token) {
    return (
      <>
        <PageHeader title={t('nav_doctors')} />
        <Empty icon="lock" title={t('admNeedsServer')} />
      </>
    );
  }

  return (
    <>
      <PageHeader title={t('nav_doctors')} subtitle={t('docSubtitle')} />
      {error ? <Banner kind="error">{error}</Banner> : null}

      <Card className="card-tight">
        <div
          className="toolbar"
          style={{ padding: 'var(--s4)' }}
          role="group"
          aria-label={t('status')}
        >
          {STATUSES.map((s) => (
            <Chip key={s} pressed={status === s} onClick={() => setStatus(s)}>
              {t(STATUS_LABEL[s])}
            </Chip>
          ))}
        </div>
        {list && !list.length ? (
          <Empty icon="doctor" title={t('docNone')} />
        ) : (
          <div className="table-wrap">
            <table className="table responsive">
              <caption className="sr-only">{t('nav_doctors')}</caption>
              <thead>
                <tr>
                  <th scope="col">{t('docApplicant')}</th>
                  <th scope="col">{t('docLicence')}</th>
                  <th scope="col">{t('docSent')}</th>
                  <th scope="col">{t('docFile')}</th>
                  <th scope="col">
                    <span className="sr-only">{t('actions')}</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {(list ?? []).map((a) => (
                  <tr key={a.id}>
                    <td data-label={t('docApplicant')}>
                      <div className="row">
                        <Avatar name={i18n.name(a.applicant)} />
                        <div>
                          <div className="strong">{i18n.name(a.applicant)}</div>
                          <div className="cell-sub">{a.applicant.email ?? a.applicant.phone}</div>
                        </div>
                      </div>
                    </td>
                    <td data-label={t('docLicence')}>{a.licenseNo}</td>
                    <td data-label={t('docSent')}>{i18n.date(a.createdAt)}</td>
                    <td data-label={t('docFile')}>
                      {kind(a.documentMime)} · {size(a.documentSize)}
                      {a.status === 'rejected' && a.rejectReason ? (
                        <div className="cell-sub">{a.rejectReason}</div>
                      ) : null}
                    </td>
                    <td style={{ textAlign: 'right' }}>
                      <Button small variant="ghost" icon="eye" onClick={() => view(a)}>
                        {t('docView')}
                      </Button>
                      {a.status === 'pending' ? (
                        <>
                          <Button small icon="check" disabled={busy} onClick={() => approve(a)}>
                            {t('docApprove')}
                          </Button>
                          <Button
                            small
                            variant="ghost-danger"
                            disabled={busy}
                            onClick={() => startReject(a)}
                          >
                            {t('docReject')}
                          </Button>
                        </>
                      ) : null}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>

      <Modal
        open={viewing !== null}
        onClose={() => setViewing(null)}
        wide
        icon="doctor"
        title={viewing ? `${i18n.name(viewing.app.applicant)} · ${viewing.app.licenseNo}` : ''}
        footer={
          viewing && viewing.app.status === 'pending' ? (
            <>
              <Button variant="ghost-danger" onClick={() => startReject(viewing.app)}>
                {t('docReject')}
              </Button>
              <Button icon="check" disabled={busy} onClick={() => approve(viewing.app)}>
                {t('docApprove')}
              </Button>
            </>
          ) : undefined
        }
      >
        {viewing ? (
          viewing.app.documentMime === 'application/pdf' ? (
            <iframe
              title={t('docFile')}
              src={viewing.url}
              style={{ width: '100%', height: '70vh', border: 0 }}
            />
          ) : (
            <img
              src={viewing.url}
              alt={t('docFile')}
              style={{ maxWidth: '100%', maxHeight: '70vh' }}
            />
          )
        ) : null}
      </Modal>

      <Modal
        open={rejecting !== null}
        onClose={() => setRejecting(null)}
        icon="warning"
        title={rejecting ? t('docRejectTitle', { name: i18n.name(rejecting.applicant) }) : ''}
        footer={
          <>
            <Button variant="ghost" onClick={() => setRejecting(null)}>
              {t('cancel')}
            </Button>
            <Button variant="danger" disabled={busy} onClick={reject}>
              {t('docReject')}
            </Button>
          </>
        }
      >
        <Field
          label={t('docReasonLabel')}
          hint={t('docReasonHint')}
          error={reasonError ? t('docReasonRequired') : undefined}
        >
          {(p) => (
            <textarea
              {...p}
              className="textarea"
              maxLength={500}
              value={reason}
              onChange={(e) => {
                setReason(e.target.value);
                setReasonError(false);
              }}
            />
          )}
        </Field>
      </Modal>
    </>
  );
}

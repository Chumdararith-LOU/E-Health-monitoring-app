import type { AdminLinkDto, AdminUserDto, AdminUserLinksDto } from '@ehealth/types';
import { useCallback, useEffect, useState } from 'react';
import { fromKhmerDigits } from '../../i18n';
import { useApp } from '../../store/AppStore';
import { useFeedback } from '../../ui/Feedback';
import { Icon } from '../../ui/Icon';
import { Avatar, Badge, Banner, Button, Card, Empty, PageHeader } from '../../ui/Kit';
import {
  accountErrorText,
  apiAdminUsers,
  apiCutLink,
  apiRevokeDoctor,
  apiSuspendUser,
  apiUserLinks,
} from '../accountsApi';

/** Admin: find an account, suspend it, and see or cut its sharing connections (US-02, US-03). */
export function UsersPage() {
  const { i18n, token } = useApp();
  const { confirm, toast } = useFeedback();
  const { t } = i18n;
  const [q, setQ] = useState('');
  const [users, setUsers] = useState<AdminUserDto[] | null>(null);
  const [open, setOpen] = useState<AdminUserDto | null>(null);
  const [links, setLinks] = useState<AdminUserLinksDto | null>(null);
  const [error, setError] = useState<string | null>(null);

  const fail = useCallback((err: unknown) => setError(accountErrorText(i18n, err)), [i18n]);

  // search on the server, a moment after typing stops
  useEffect(() => {
    if (!token) return;
    const ctrl = new AbortController();
    const timer = setTimeout(() => {
      apiAdminUsers(fromKhmerDigits(q).trim(), token, ctrl.signal)
        .then((res) => {
          setUsers(res.users);
          setError(null);
        })
        .catch((err) => {
          if (!ctrl.signal.aborted) fail(err);
        });
    }, 250);
    return () => {
      ctrl.abort();
      clearTimeout(timer);
    };
  }, [q, token, fail]);

  const showLinks = async (u: AdminUserDto) => {
    if (!token) return;
    setOpen(u);
    setLinks(null);
    try {
      setLinks(await apiUserLinks(u.id, token));
    } catch (err) {
      fail(err);
    }
  };

  const setSuspended = async (u: AdminUserDto, suspended: boolean) => {
    if (!token) return;
    const name = i18n.name(u);
    if (suspended) {
      const ok = await confirm({
        title: t('admSuspendTitle', { name }),
        body: t('admSuspendBody'),
        confirmLabel: t('admSuspend'),
        danger: true,
        icon: 'users',
      });
      if (!ok) return;
    }
    try {
      const next = await apiSuspendUser(u.id, suspended, token);
      setUsers((all) => all?.map((x) => (x.id === next.id ? next : x)) ?? null);
      toast({ message: t(suspended ? 'admSuspendedDone' : 'admRestoredDone', { name }) });
    } catch (err) {
      fail(err);
    }
  };

  const revokeDoctor = async (u: AdminUserDto) => {
    if (!token) return;
    const ok = await confirm({
      title: t('docRevokeTitle', { name: i18n.name(u) }),
      body: t('docRevokeBody'),
      confirmLabel: t('docRevoke'),
      danger: true,
      icon: 'doctor',
    });
    if (!ok) return;
    try {
      const next = await apiRevokeDoctor(u.id, token);
      setUsers((all) => all?.map((x) => (x.id === next.id ? next : x)) ?? null);
      toast({ message: t('docRevokedDone', { name: i18n.name(u) }) });
    } catch (err) {
      fail(err);
    }
  };

  const cut = async (link: AdminLinkDto) => {
    if (!token || !open) return;
    const ok = await confirm({
      title: t('admCutTitle'),
      body: t('admCutBody', { a: i18n.name(open), b: i18n.name(link.person) }),
      confirmLabel: t('remove'),
      danger: true,
      icon: 'link',
    });
    if (!ok) return;
    try {
      await apiCutLink(open.id, link.id, token);
      setLinks(await apiUserLinks(open.id, token));
      toast({ message: t('linkRemoved') });
    } catch (err) {
      fail(err);
    }
  };

  const linkList = (title: string, list: AdminLinkDto[]) => (
    <>
      <h3>{title}</h3>
      {!list.length ? <p className="muted">{t('admNone')}</p> : null}
      {list.map((l) => (
        <div key={l.id} className="row">
          <Avatar name={i18n.name(l.person)} />
          <div className="grow">
            <div className="strong">{i18n.name(l.person)}</div>
            <div className="cell-sub">
              {l.person.email ?? l.person.phone} ·{' '}
              {t(l.permission === 'write' ? 'admWrite' : 'admRead')}
              {l.status === 'pending' ? ` · ${t('admPending')}` : ''}
            </div>
          </div>
          <Button
            small
            variant="ghost-danger"
            icon="delete"
            onClick={() => cut(l)}
            aria-label={`${t('remove')}: ${i18n.name(l.person)}`}
          >
            {t('remove')}
          </Button>
        </div>
      ))}
    </>
  );

  if (!token) {
    return (
      <>
        <PageHeader title={t('nav_users')} />
        <Empty icon="lock" title={t('admNeedsServer')} />
      </>
    );
  }

  return (
    <>
      <PageHeader title={t('nav_users')} subtitle={t('admSubtitle')} />
      {error ? <Banner kind="error">{error}</Banner> : null}

      {open ? (
        <Card>
          <div className="row">
            <h2 className="grow">{t('admLinksOf', { name: i18n.name(open) })}</h2>
            <Button small variant="ghost" onClick={() => setOpen(null)}>
              {t('admClose')}
            </Button>
          </div>
          {links ? (
            <div className="stack">
              {linkList(t('admSharesWith'), links.sharesWith)}
              {linkList(t('admHasAccessTo'), links.hasAccessTo)}
            </div>
          ) : null}
        </Card>
      ) : null}

      <Card className="card-tight">
        <div className="toolbar" style={{ padding: 'var(--s4)' }}>
          <div className="search">
            <Icon name="search" />
            <input
              className="input"
              type="search"
              placeholder={t('search')}
              aria-label={t('search')}
              value={q}
              onChange={(e) => setQ(e.target.value)}
            />
          </div>
        </div>
        {users && !users.length ? (
          <Empty icon="search" title={t('noMatch')} />
        ) : (
          <div className="table-wrap">
            <table className="table responsive">
              <caption className="sr-only">{t('nav_users')}</caption>
              <thead>
                <tr>
                  <th scope="col">{t('colName')}</th>
                  <th scope="col">{t('colPhone')}</th>
                  <th scope="col">{t('status')}</th>
                  <th scope="col">
                    <span className="sr-only">{t('actions')}</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {(users ?? []).map((u) => (
                  <tr key={u.id}>
                    <td data-label={t('colName')}>
                      <div className="row">
                        <Avatar name={i18n.name(u)} />
                        <div className="strong">{i18n.name(u)}</div>
                      </div>
                    </td>
                    <td data-label={t('colPhone')}>{u.email ?? u.phone}</td>
                    <td data-label={t('status')}>
                      {u.role === 'admin' ? (
                        <Badge kind="info">{t('admAdmin')}</Badge>
                      ) : u.suspendedAt ? (
                        <Badge kind="low">{t('admSuspended')}</Badge>
                      ) : (
                        <Badge kind="normal">{t('status_active')}</Badge>
                      )}
                      {u.role === 'doctor' ? (
                        <>
                          {' '}
                          <Badge kind="info" icon="doctor">
                            {t('docDoctor')}
                          </Badge>
                        </>
                      ) : null}
                    </td>
                    <td style={{ textAlign: 'right' }}>
                      <Button small variant="ghost" icon="link" onClick={() => showLinks(u)}>
                        {t('admLinks')}
                      </Button>
                      {u.role === 'doctor' ? (
                        <Button small variant="ghost-danger" onClick={() => revokeDoctor(u)}>
                          {t('docRevoke')}
                        </Button>
                      ) : null}
                      {u.role !== 'admin' ? (
                        <Button
                          small
                          variant={u.suspendedAt ? 'ghost' : 'ghost-danger'}
                          onClick={() => setSuspended(u, !u.suspendedAt)}
                        >
                          {t(u.suspendedAt ? 'admRestore' : 'admSuspend')}
                        </Button>
                      ) : null}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <div className="pager">
          <span className="small muted">{t('usersCount', { n: users?.length ?? 0 })}</span>
        </div>
      </Card>
    </>
  );
}

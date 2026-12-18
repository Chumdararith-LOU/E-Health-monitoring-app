import { useState } from 'react';
import { DEMO_LOGINS } from '../data/seed';
import { fromKhmerDigits } from '../i18n';
import { useApp } from '../store/AppStore';
import { Icon } from '../ui/Icon';
import { Avatar, Banner, Button, Field, Segmented } from '../ui/Kit';
import { accountErrorText, apiLogin, isOffline, userFromDto } from './accountsApi';
import { ResetPasswordPanel } from './ResetPasswordPanel';

export function SignInPage() {
  const { i18n, state, dispatch, setSettings, signIn, userById } = useApp();
  const { t } = i18n;
  const [id, setId] = useState('');
  const [pw, setPw] = useState('');
  const [show, setShow] = useState(false);
  const [err, setErr] = useState<{ id?: string; pw?: string; form?: string }>({});
  const [busy, setBusy] = useState(false);
  const [mode, setMode] = useState<'signin' | 'reset'>('signin');
  const [resetDone, setResetDone] = useState(false);

  // Without the API (not running) the page falls back to the local demo accounts.
  const signInLocally = () => {
    const norm = (v: string) => fromKhmerDigits(v).toLowerCase().replace(/[\s-]/g, '');
    const u = state.data.users.find((x) => norm(x.phone) === norm(id));
    if (!u) return { form: t('errNoAccount') };
    if (u.role !== 'doctor' && u.role !== 'admin') return { form: t('errMobileOnly') };
    signIn(u.id);
    return {};
  };

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    const next: typeof err = {};
    if (!id.trim()) next.id = t('errIdRequired');
    if (pw.length < 6) next.pw = t('errPasswordShort', { n: 6 });
    if (next.id || next.pw) return setErr(next);

    setBusy(true);
    setResetDone(false);
    try {
      const { token, user } = await apiLogin({
        identifier: fromKhmerDigits(id.trim()),
        password: pw,
      });
      // the web portal is for doctors and admins; the demo data still knows older doctor accounts
      const portalUser = user.role === 'admin' || user.role === 'doctor' || userById(user.id)?.role === 'doctor';
      if (!portalUser) setErr({ form: t('errMobileOnly') });
      else dispatch({ type: 'signInApi', user: userFromDto(user), token });
    } catch (error) {
      setErr(isOffline(error) ? signInLocally() : { form: accountErrorText(i18n, error) });
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="signin">
      <header className="topbar">
        <div className="brand">
          <span className="brand-logo"><Icon name="heartPulse" size={24} /></span>
          <span><b className="brand-name">{t('appName')}</b><br /><span className="brand-sub">{t('webTagline')}</span></span>
        </div>
        <div className="right">
          <Segmented
            label={t('language')}
            value={state.settings.lang}
            onChange={(lang) => setSettings({ lang })}
            options={[
              { value: 'km', label: t('khmer') },
              { value: 'en', label: t('english') },
            ]}
          />
        </div>
      </header>
      <main className="signin-main" id="main">
        <div className="signin-box">
          {mode === 'reset' ? (
            <ResetPasswordPanel
              onBack={(done) => {
                setMode('signin');
                setResetDone(done);
              }}
            />
          ) : null}
          {mode === 'signin' ? (
            <>
              <section className="stack">
                <div>
                  <h1 id="page-title">{t('signIn')}</h1>
                  <p className="muted">{t('signInSubtitle')}</p>
                </div>
                <form className="stack" onSubmit={submit} noValidate>
                  {resetDone ? <Banner>{t('acctResetDone')}</Banner> : null}
                  {err.form ? <Banner kind="error">{err.form}</Banner> : null}
                  <Field label={t('emailOrPhone')} error={err.id}>
                    {(p) => (
                      <input
                        {...p}
                        className="input"
                        value={id}
                        autoComplete="username"
                        placeholder="023 900 100"
                        onChange={(e) => {
                          setId(e.target.value);
                          setErr({});
                        }}
                      />
                    )}
                  </Field>
                  <Field label={t('password')} error={err.pw}>
                    {(p) => (
                      <div className="input-wrap password-input">
                        <input
                          {...p}
                          className="input"
                          type={show ? 'text' : 'password'}
                          value={pw}
                          autoComplete="current-password"
                          onChange={(e) => {
                            setPw(e.target.value);
                            setErr({});
                          }}
                        />
                        <button
                          type="button"
                          className="btn btn-ghost btn-sm"
                          style={{ position: 'absolute', right: 4 }}
                          onClick={() => setShow(!show)}
                          aria-pressed={show}
                        >
                          <Icon name={show ? 'eyeOff' : 'eye'} size={18} />
                          {show ? t('hidePassword') : t('showPassword')}
                        </button>
                      </div>
                    )}
                  </Field>
                  <Button type="submit" icon="login" block disabled={busy}>
                    {t('signIn')}
                  </Button>
                  <Button variant="ghost" block onClick={() => setMode('reset')}>
                    {t('acctForgot')}
                  </Button>
                </form>
              </section>

              <section className="demo-accounts" aria-labelledby="demo-h">
                <h2 id="demo-h">
                  {t('demoAccounts')}
                </h2>
                <p className="small muted">{t('demoHint')}</p>
                {DEMO_LOGINS.map((d) => {
                  const u = userById(d.userId);
                  return (
                    <button
                      key={d.userId}
                      type="button"
                      className="account-btn"
                      onClick={() => signIn(d.userId)}
                    >
                      <Avatar name={i18n.name(u)} />
                      <span className="grow">
                        <strong>{i18n.name(u)}</strong>
                        <br />
                        <span className="small muted">
                          {i18n.role(d.role)} · {u?.phone}
                        </span>
                      </span>
                      <Icon name="chevronRight" />
                    </button>
                  );
                })}
                <p className="small muted">{t('aboutDemoBody')}</p>
              </section>
            </>
          ) : null}
        </div>
      </main>
    </div>
  );
}

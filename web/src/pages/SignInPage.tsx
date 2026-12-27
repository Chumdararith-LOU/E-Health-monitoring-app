import { useState } from 'react';
import { fromKhmerDigits } from '../i18n';
import { useApp } from '../store/AppStore';
import { Icon } from '../ui/Icon';
import { Banner, Button, Field, Segmented } from '../ui/Kit';
import { accountErrorText, apiLogin, userFromDto } from './accountsApi';
import { GetAppPanel } from './GetAppPanel';
import { ResetPasswordPanel } from './ResetPasswordPanel';

export function SignInPage() {
  const { i18n, state, dispatch, setSettings } = useApp();
  const { t } = i18n;
  const [id, setId] = useState('');
  const [pw, setPw] = useState('');
  const [show, setShow] = useState(false);
  const [err, setErr] = useState<{ id?: string; pw?: string; form?: string }>({});
  const [busy, setBusy] = useState(false);
  const [mode, setMode] = useState<'signin' | 'reset' | 'app'>('signin');
  const [resetDone, setResetDone] = useState(false);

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
      // the web portal is for doctors and admins; everyone else uses the mobile app
      const portalUser = user.role === 'admin' || user.role === 'doctor';
      if (!portalUser) setMode('app'); // nobody is signed in: they are sent to the mobile app
      else dispatch({ type: 'signInApi', user: userFromDto(user), token });
    } catch (error) {
      setErr({ form: accountErrorText(i18n, error) });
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
          {mode === 'app' ? <GetAppPanel onBack={() => setMode('signin')} /> : null}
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
                  <Button variant="ghost" block icon="phone" onClick={() => setMode('app')}>
                    {t('appPatient')}
                  </Button>
                </form>
              </section>

            </>
          ) : null}
        </div>
      </main>
    </div>
  );
}

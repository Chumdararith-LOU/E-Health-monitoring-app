import { HashRouter, Navigate, NavLink, Outlet, Route, Routes, useLocation } from 'react-router-dom';
import { useEffect, useRef } from 'react';
import { Role } from './data/types';
import type { StringKey } from './i18n/en';
import { DashboardPage, type PatientListState } from './pages/DashboardPage';
import { PatientPage } from './pages/PatientPage';
import { SettingsPage } from './pages/SettingsPage';
import { SignInPage } from './pages/SignInPage';
import { FieldsPage } from './pages/admin/FieldsPage';
import { ReadingsSupportPage } from './pages/admin/ReadingsSupportPage';
import { DoctorApplicationsPage } from './pages/admin/DoctorApplicationsPage';
import { UsersPage } from './pages/admin/UsersPage';
import { AppProvider, useApp } from './store/AppStore';
import { FeedbackProvider, useFeedback } from './ui/Feedback';
import { Icon, IconName } from './ui/Icon';
import { Avatar, Empty, Segmented } from './ui/Kit';

interface NavItem {
  to: string;
  label: StringKey;
  icon: IconName;
}

/** Navigation depends on the role; order and icons never change. */
const NAV: Record<'doctor' | 'admin', NavItem[]> = {
  doctor: [
    { to: '/patients', label: 'nav_patients', icon: 'patients' },
    { to: '/settings', label: 'nav_settings', icon: 'settings' },
  ],
  admin: [
    { to: '/admin/users', label: 'nav_users', icon: 'users' },
    { to: '/admin/doctors', label: 'nav_doctors', icon: 'doctor' },
    { to: '/admin/fields', label: 'nav_fields', icon: 'fields' },
    { to: '/admin/readings', label: 'nav_readings', icon: 'readings' },
    { to: '/settings', label: 'nav_settings', icon: 'settings' },
  ],
};

export const homeFor = (role?: Role) => (role === 'admin' ? '/admin/users' : '/patients');

function Brand() {
  const { i18n } = useApp();
  return (
    <>
      <span className="brand-logo">
        <Icon name="heartPulse" size={24} />
      </span>
      <span>
        <span className="brand-name">{i18n.t('appName')}</span>
        <br />
        <span className="brand-sub">{i18n.t('webTagline')}</span>
      </span>
    </>
  );
}

function Shell() {
  const { user, i18n, state, setSettings, signOut } = useApp();
  const { confirm } = useFeedback();
  const loc = useLocation();
  const drawer = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const desktop = window.matchMedia('(min-width: 901px)');
    const closeDrawer = () => drawer.current?.close();
    desktop.addEventListener('change', closeDrawer);
    return () => desktop.removeEventListener('change', closeDrawer);
  }, []);
  const patientList = useRef<PatientListState | null>(null);
  useEffect(() => {
    drawer.current?.close();
    if (loc.pathname === '/patients' && patientList.current?.focusedId) {
      const link = document.getElementById(patientList.current.focusedId);
      patientList.current.focusedId = null;
      if (link) {
        window.scrollTo(0, patientList.current.scroll);
        link.focus({ preventScroll: true });
        return;
      }
    }
    // Move focus to the page heading on navigation so screen readers announce the new page.
    const h = document.getElementById('page-title');
    h?.setAttribute('tabindex', '-1');
    h?.focus({ preventScroll: true });
    window.scrollTo(0, 0);
  }, [loc.pathname]);

  if (!user) return <Navigate to="/signin" replace />;
  if (user.role !== 'doctor' && user.role !== 'admin') return <Navigate to="/signin" replace />;
  const items = NAV[user.role];
  const doSignOut = async () => {
    if (await confirm({ title: i18n.t('signOutConfirm'), confirmLabel: i18n.t('signOut'), icon: 'logout' })) signOut();
  };

  const navigation = items.map((item) => (
    <NavLink key={item.to} to={item.to}>
      <Icon name={item.icon} size={21} />
      {i18n.t(item.label)}
    </NavLink>
  ));

  return (
    <div className={`shell shell-${user.role}`}>
      <a className="skip-link" href="#main" onClick={(event) => {
        event.preventDefault();
        document.getElementById('main')?.focus();
      }}>{i18n.t('skipToContent')}</a>
      <header className="topbar">
        {user.role === 'doctor' && (
          <button className="icon-btn menu-toggle" aria-label={i18n.t('mainNav')} aria-haspopup="dialog"
            onClick={() => drawer.current?.showModal()}>
            <Icon name="menu" size={24} />
          </button>
        )}
        <NavLink to={homeFor(user.role)} className="brand"><Brand /></NavLink>
        <div className="right row">
          <span className="demo-label">{i18n.t('demo')}</span>
          <Segmented
            label={i18n.t('language')}
            value={state.settings.lang}
            onChange={(lang) => setSettings({ lang })}
            options={[
              { value: 'km', label: i18n.t('khmer') },
              { value: 'en', label: i18n.t('english') },
            ]}
          />
          <div className="user-chip">
            <Avatar name={i18n.name(user)} />
            <div><strong>{i18n.name(user)}</strong><div className="small muted">{i18n.role(user.role)}</div></div>
          </div>
          <button className="icon-btn" aria-label={i18n.t('signOut')} title={i18n.t('signOut')} onClick={doSignOut}>
            <Icon name="logout" />
          </button>
        </div>
      </header>
      <aside className="sidebar">
        <nav className="nav" aria-label={i18n.t('mainNav')}>{navigation}</nav>
      </aside>
      <main id="main" className="content" tabIndex={-1}>
        <Outlet context={patientList} />
      </main>
      {user.role === 'doctor' ? (
        <dialog className="nav-drawer" ref={drawer} aria-label={i18n.t('mainNav')}
          onClick={(event) => { if (event.target === event.currentTarget) drawer.current?.close(); }}>
          <div>
            <div className="row">
              <strong>{i18n.name(user)}</strong>
              <button className="icon-btn right" aria-label={i18n.t('close')} onClick={() => drawer.current?.close()}>
                <Icon name="close" />
              </button>
            </div>
            <nav className="nav" aria-label={i18n.t('mainNav')} onClick={() => drawer.current?.close()}>
              {navigation}
            </nav>
          </div>
        </dialog>
      ) : (
        <nav className="bottom-nav" aria-label={i18n.t('mainNav')}>{navigation}</nav>
      )}
    </div>
  );
}

function RequireRole({ roles, children }: { roles: Role[]; children: React.ReactNode }) {
  const { user } = useApp();
  if (!user) return <Navigate to="/signin" replace />;
  if (!roles.includes(user.role)) return <Navigate to={homeFor(user.role)} replace />;
  return <>{children}</>;
}

function Home() {
  const { user } = useApp();
  return <Navigate to={user ? homeFor(user.role) : '/signin'} replace />;
}

function NotFound() {
  const { i18n, user } = useApp();
  return (
    <Empty icon="search" title={i18n.t('notFound')}>
      <NavLink className="btn btn-secondary" to={homeFor(user?.role)}>
        {i18n.t('goHome')}
      </NavLink>
    </Empty>
  );
}

function SignInRoute() {
  const { user } = useApp();
  if (user && (user.role === 'doctor' || user.role === 'admin')) return <Navigate to={homeFor(user.role)} replace />;
  return <SignInPage />;
}

export default function App() {
  return (
    <AppProvider>
      <FeedbackProvider>
        <HashRouter>
          <Routes>
            <Route path="/signin" element={<SignInRoute />} />
            <Route element={<Shell />}>
              <Route index element={<Home />} />
              <Route path="/patients" element={<RequireRole roles={['doctor']}><DashboardPage /></RequireRole>} />
              <Route path="/patients/:id" element={<RequireRole roles={['doctor', 'admin']}><PatientPage /></RequireRole>} />
              <Route path="/admin/users" element={<RequireRole roles={['admin']}><UsersPage /></RequireRole>} />
              <Route path="/admin/doctors" element={<RequireRole roles={['admin']}><DoctorApplicationsPage /></RequireRole>} />
              <Route path="/admin/fields" element={<RequireRole roles={['admin']}><FieldsPage /></RequireRole>} />
              <Route path="/admin/readings" element={<RequireRole roles={['admin']}><ReadingsSupportPage /></RequireRole>} />
              <Route path="/settings" element={<SettingsPage />} />
              <Route path="*" element={<NotFound />} />
            </Route>
          </Routes>
        </HashRouter>
      </FeedbackProvider>
    </AppProvider>
  );
}

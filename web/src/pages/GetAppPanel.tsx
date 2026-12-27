import { useEffect, useRef, useState } from 'react';
import { useApp } from '../store/AppStore';
import { Icon } from '../ui/Icon';
import { Button } from '../ui/Kit';

// Where patients get the app (a page or the APK file). Set VITE_APP_DOWNLOAD_URL when the web is built.
// With no address, the Download button is left out instead of pointing nowhere.
const DOWNLOAD_URL = (import.meta.env.VITE_APP_DOWNLOAD_URL as string | undefined)?.trim();
export const OPEN_APP_URL = 'ehealth://open';

/** The web portal is for doctors and admins. Everyone else is sent to the mobile app. */
export function GetAppPanel({ onBack }: { onBack: () => void }) {
  const { i18n } = useApp();
  const { t } = i18n;
  const [notOpened, setNotOpened] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);

  // If the app is installed the phone leaves this page. If it is still here a moment later,
  // the app probably is not installed.
  const tryOpen = () => {
    clearTimeout(timer.current);
    timer.current = setTimeout(() => {
      if (document.visibilityState === 'visible') setNotOpened(true);
    }, 1500);
  };

  return (
    <section className="stack" aria-labelledby="getapp-h">
      <div>
        <span className="brand-logo"><Icon name="phone" size={24} /></span>
        <h1 id="getapp-h">{t('appTitle')}</h1>
        <p className="muted">{t('appBody')}</p>
      </div>
      <a className="btn btn-primary btn-block" href={OPEN_APP_URL} onClick={tryOpen}>
        <Icon name="phone" size={20} />
        {t('appOpen')}
      </a>
      {DOWNLOAD_URL ? (
        <a className={`btn btn-${notOpened ? 'primary' : 'secondary'} btn-block`} href={DOWNLOAD_URL}>
          <Icon name="down" size={20} />
          {t('appDownload')}
        </a>
      ) : null}
      {notOpened ? <p className="small muted" role="status">{t('appNotOpened')}</p> : null}
      <Button variant="ghost" block onClick={onBack}>
        {t('appBack')}
      </Button>
    </section>
  );
}

import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './styles/tokens.css';
import './styles/ui.css';
import './styles/shell.css';
import './styles/landing.css';
import './styles/auth.css';
import './styles/motion.css';
import App from './App';

// Ask the old Pairzee worker to update to its retirement script without
// registering a service worker for anyone visiting the download site anew.
if ('serviceWorker' in navigator) {
  void navigator.serviceWorker.getRegistration()
    .then((registration) => {
      const worker = registration?.active ?? registration?.waiting ?? registration?.installing;
      if (worker && new URL(worker.scriptURL).pathname === '/sw.js') return registration?.update();
    })
    .catch(() => undefined);
}

createRoot(document.getElementById('root')!).render(
  <StrictMode><App /></StrictMode>,
);

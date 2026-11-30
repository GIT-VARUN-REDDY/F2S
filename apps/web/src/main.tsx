import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './styles/tokens.css';
import './styles/ui.css';
import './styles/shell.css';
import './styles/landing.css';
import './styles/auth.css';
import './styles/discover.css';
import './styles/profile.css';
import './styles/pair.css';
import './styles/motion.css';
import App from './App';
import { registerServiceWorker } from './lib/push';
import { AuthProvider, captureReferral } from './state/auth';
import { LiveProvider } from './state/live';
import { ToastProvider } from './state/toast';

captureReferral();
void registerServiceWorker();

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <ToastProvider>
      <AuthProvider>
        <LiveProvider>
          <App />
        </LiveProvider>
      </AuthProvider>
    </ToastProvider>
  </StrictMode>,
);

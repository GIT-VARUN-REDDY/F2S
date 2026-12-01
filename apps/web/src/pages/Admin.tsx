import { RevealImage } from '../ui/RevealImage';
import { useCallback, useEffect, useState } from 'react';
import type { UserLite } from '@f2s/shared';
import { ApiError, endpoints } from '../lib/api';
import { Link } from '../lib/router';
import { useSeo } from '../lib/seo';
import { useAuth } from '../state/auth';
import { useToast } from '../state/toast';
import { Avatar, Button, Spinner } from '../ui/kit';

interface VerificationItem {
  user: UserLite;
  submittedAt: string | null;
  selfieUrl: string | null;
}

interface ReportItem {
  id: string;
  reason: string;
  details: string;
  createdAt: string;
  reporter: UserLite | null;
  target: (UserLite & { discoverable?: boolean }) | null;
}

type Analytics = Awaited<ReturnType<typeof endpoints.adminAnalytics>>;
const pageNames: Record<string, string> = {
  '/': 'Home', '/onboarding': 'Onboarding', '/discover': 'Find Pair', '/pair': 'Pair Space',
  '/profile': 'Profile', '/safety': 'Safety', '/privacy': 'Privacy', '/terms': 'Terms',
  '/admin': 'Moderator',
};

function ModeratorAnalytics() {
  const [data, setData] = useState<Analytics | null>(null);
  const [error, setError] = useState(false);

  useEffect(() => {
    let active = true;
    let pending = false;
    const refresh = async () => {
      if (pending || document.visibilityState !== 'visible') return;
      pending = true;
      try {
        const next = await endpoints.adminAnalytics();
        if (active) { setData(next); setError(false); }
      } catch {
        if (active) setError(true);
      } finally {
        pending = false;
      }
    };
    void refresh();
    const timer = window.setInterval(() => void refresh(), 30_000);
    document.addEventListener('visibilitychange', refresh);
    return () => {
      active = false;
      window.clearInterval(timer);
      document.removeEventListener('visibilitychange', refresh);
    };
  }, []);

  const rate = ({ eligible, returned }: Analytics['day1']) =>
    eligible ? `${(100 * returned / eligible).toFixed(1)}% (${returned}/${eligible})` : 'Not enough data';
  const date = (value: string) => new Date(value).toLocaleString();

  return (
    <section className="glass glass--lg" style={{ padding: 24, display: 'grid', gap: 16 }}>
      <h2>Platform activity</h2>
      {error && <p role="status">Analytics couldn’t refresh. The dashboard will retry automatically.</p>}
      {!data && !error && <Spinner label="Loading analytics" />}
      {data && (
        <>
          <dl style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(130px, 1fr))', gap: 16 }}>
            {[
              ['Live users', data.liveUsers], ['Total joined', data.totalUsers], ['Joined in 7 days', data.newUsers],
              ['Active today (UTC)', data.activeToday], ['Recorded opens', data.opens],
              ['Day 1 retention', rate(data.day1)], ['Day 7 retention', rate(data.day7)],
            ].map(([label, value]) => (
              <div key={label}><dt>{label}</dt><dd><strong>{value}</strong></dd></div>
            ))}
          </dl>
          <p style={{ color: 'var(--ink-2)' }}>
            Live means active in the last 2 minutes. Opens count a return after 30 minutes of inactivity.
            Retention measures return days after the first recorded open, using mature cohorts from the last 30 UTC calendar days.
          </p>
          {data.users.length > 0 ? (
            <div style={{ overflowX: 'auto' }} tabIndex={0} role="region" aria-label="Recent user activity">
              <table style={{ width: '100%', textAlign: 'left', borderSpacing: '12px 8px' }}>
                <caption>Most recently active accounts (up to 100)</caption>
                <thead><tr>
                  {['User', 'Joined', 'Status', 'Last seen', 'Last page', 'Opens', 'Open times'].map(label =>
                    <th key={label} scope="col">{label}</th>,
                  )}
                </tr></thead>
                <tbody>
                  {data.users.map(user => (
                    <tr key={user.id}>
                      <th scope="row">{user.name}</th>
                      <td>{date(user.joinedAt)}</td>
                      <td>{user.live ? 'Live' : 'Away'}</td>
                      <td>{date(user.lastSeenAt)}</td>
                      <td>{pageNames[user.lastPage] ?? user.lastPage}</td>
                      <td>{user.opens}</td>
                      <td>
                        <details>
                          <summary>Latest {user.recentOpens.length}</summary>
                          <ul>{user.recentOpens.map(open => <li key={open}>{date(open)}</li>)}</ul>
                        </details>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <p>No signed-in activity recorded yet.</p>}
        </>
      )}
    </section>
  );
}

export default function Admin() {
  useSeo({ title: 'Moderator', path: '/admin', noindex: true });
  const { user } = useAuth();
  const toast = useToast();

  const [verifications, setVerifications] = useState<VerificationItem[]>([]);
  const [reports, setReports] = useState<ReportItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [v, r] = await Promise.all([endpoints.adminVerifications(), endpoints.adminReports()]);
      setVerifications(v.items);
      setReports(r.items);
    } catch (err) {
      toast.error(err instanceof ApiError ? err.message : 'Failed to load moderation queues.');
    } finally {
      setLoading(false);
    }
  }, [toast]);

  useEffect(() => {
    if (user?.role === 'admin') void load();
    else setLoading(false);
  }, [user?.role, load]);

  if (user?.role !== 'admin') {
    return (
      <div className="page container" style={{ maxWidth: 640, paddingBlock: '48px' }}>
        <section className="glass glass--xl" style={{ padding: 28, borderRadius: 24 }}>
          <h1>Moderator access required</h1>
          <p style={{ color: 'var(--ink-2)', marginTop: 8 }}>
            Your account does not have moderator permissions. Add your email to <code>ADMIN_EMAILS</code> and refresh.
          </p>
          <div style={{ marginTop: 18 }}>
            <Link to="/" className="btn btn--primary">
              Back home
            </Link>
          </div>
        </section>
      </div>
    );
  }

  const reviewVerification = async (userId: string, approve: boolean) => {
    setBusy(userId);
    try {
      await endpoints.adminReviewVerification(userId, approve);
      setVerifications((items) => items.filter((i) => i.user.id !== userId));
      toast.show(approve ? 'Verification approved.' : 'Verification rejected.');
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(null);
    }
  };

  const reviewReport = async (id: string, hideTarget: boolean) => {
    setBusy(id);
    try {
      await endpoints.adminReviewReport(id, hideTarget);
      setReports((items) => items.filter((i) => i.id !== id));
      toast.show(hideTarget ? 'Report reviewed and user hidden from Discover.' : 'Report marked as reviewed.');
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(null);
    }
  };

  return (
    <div className="page container" style={{ maxWidth: 900, paddingBlock: '32px', display: 'grid', gap: 24 }}>
      <header style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12 }}>
        <div>
          <h1>Moderator</h1>
          <p style={{ color: 'var(--ink-2)', marginTop: 4 }}>Review selfie verifications and safety reports.</p>
        </div>
        <Button variant="glass" size="sm" icon="refresh" onClick={() => void load()} loading={loading}>
          Refresh
        </Button>
      </header>

      <ModeratorAnalytics />

      {loading ? (
        <div className="panel-loading">
          <Spinner label="Loading queues" />
        </div>
      ) : (
        <>
          <section className="glass glass--lg" style={{ padding: 24, borderRadius: 24, display: 'grid', gap: 16 }}>
            <h2>Pending verifications ({verifications.length})</h2>
            {verifications.length === 0 ? (
              <p style={{ color: 'var(--ink-2)' }}>No pending selfie verifications.</p>
            ) : (
              <div style={{ display: 'grid', gap: 16 }}>
                {verifications.map((item) => (
                  <div
                    key={item.user.id}
                    className="glass glass--md"
                    style={{ padding: 16, borderRadius: 18, display: 'grid', gap: 12 }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
                      <Avatar name={item.user.name} photo={item.user.photo} size={44} />
                      <div className="grow">
                        <strong>{item.user.name}</strong>
                        <p style={{ fontSize: '0.85rem', color: 'var(--ink-2)' }}>
                          Submitted {item.submittedAt ? new Date(item.submittedAt).toLocaleString() : 'recently'}
                        </p>
                      </div>
                    </div>
                    {item.selfieUrl ? (
                      <RevealImage
                        src={item.selfieUrl}
                        alt={`Verification selfie for ${item.user.name}`}
                        style={{ maxWidth: 260, borderRadius: 12, border: '1px solid var(--line)' }}
                      />
                    ) : null}
                    <div style={{ display: 'flex', gap: 10 }}>
                      <Button
                        variant="primary"
                        size="sm"
                        loading={busy === item.user.id}
                        onClick={() => void reviewVerification(item.user.id, true)}
                      >
                        Approve
                      </Button>
                      <Button
                        variant="danger"
                        size="sm"
                        loading={busy === item.user.id}
                        onClick={() => void reviewVerification(item.user.id, false)}
                      >
                        Reject
                      </Button>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </section>

          <section className="glass glass--lg" style={{ padding: 24, borderRadius: 24, display: 'grid', gap: 16 }}>
            <h2>Open reports ({reports.length})</h2>
            {reports.length === 0 ? (
              <p style={{ color: 'var(--ink-2)' }}>No open reports.</p>
            ) : (
              <div style={{ display: 'grid', gap: 16 }}>
                {reports.map((rep) => (
                  <div
                    key={rep.id}
                    className="glass glass--md"
                    style={{ padding: 16, borderRadius: 18, display: 'grid', gap: 10 }}
                  >
                    <div style={{ display: 'flex', justifyContent: 'space-between', gap: 12, flexWrap: 'wrap' }}>
                      <strong>
                        {rep.target?.name ?? 'Unknown user'} reported by {rep.reporter?.name ?? 'Unknown'}
                      </strong>
                      <span style={{ fontSize: '0.85rem', color: 'var(--ink-2)' }}>
                        {new Date(rep.createdAt).toLocaleString()}
                      </span>
                    </div>
                    <p style={{ fontSize: '0.9rem' }}>
                      <strong>Reason:</strong> {rep.reason}
                    </p>
                    {rep.details ? <p style={{ fontSize: '0.9rem', color: 'var(--ink-2)' }}>{rep.details}</p> : null}
                    <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                      <Button
                        variant="glass"
                        size="sm"
                        loading={busy === rep.id}
                        onClick={() => void reviewReport(rep.id, false)}
                      >
                        Mark reviewed
                      </Button>
                      <Button
                        variant="danger"
                        size="sm"
                        loading={busy === rep.id}
                        onClick={() => void reviewReport(rep.id, true)}
                      >
                        Hide user & review
                      </Button>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </section>
        </>
      )}
    </div>
  );
}

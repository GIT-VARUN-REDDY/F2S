import { useCallback, useEffect, useRef, useState } from 'react';
import type { NotificationDTO } from '@twyne/shared';
import { timeAgo } from '../lib/format';
import { notificationText } from '../lib/notifText';
import { useLive } from '../state/live';
import { useToast } from '../state/toast';
import { Avatar, Badge, Button, Empty, IconButton } from '../ui/kit';
import { Icon } from '../ui/icons';
import { cx } from '../lib/format';

function NotificationRow({ n }: { n: NotificationDTO }) {
  const { incoming, pair, acceptRequest, declineRequest, setBellOpen } = useLive();
  const toast = useToast();
  const [busy, setBusy] = useState<'accept' | 'decline' | null>(null);

  const request = n.type === 'pair_request' ? incoming.find((r) => r.id === n.data.requestId) : undefined;
  const who = n.actor?.name ?? 'Someone';
  const text = notificationText(n);

  const run = async (kind: 'accept' | 'decline') => {
    if (!request) return;
    setBusy(kind);
    try {
      if (kind === 'accept') {
        await acceptRequest(request.id);
        setBellOpen(false);
      } else {
        await declineRequest(request.id);
      }
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(null);
    }
  };

  return (
    <li className={cx('notif', !n.readAt && 'is-unread')}>
      <Avatar name={who} photo={n.actor?.photo} size={44} />
      <div>
        <p className="notif__text">
          {text.startsWith(who) ? (
            <>
              <strong>{who}</strong>
              {text.slice(who.length)}
            </>
          ) : (
            text
          )}
        </p>
        <p className="notif__time">{timeAgo(n.createdAt)}</p>
        {request?.message ? <p className="notif__msg">“{request.message}”</p> : null}
        {request ? (
          <div className="notif__actions">
            <Button size="sm" variant="primary" icon="check" loading={busy === 'accept'} disabled={!!busy || !!pair} onClick={() => run('accept')}>
              Accept
            </Button>
            <Button size="sm" variant="glass" loading={busy === 'decline'} disabled={!!busy} onClick={() => run('decline')}>
              Decline
            </Button>
          </div>
        ) : null}
        {request && pair ? <p className="notif__time">End your current pair to accept new requests.</p> : null}
      </div>
    </li>
  );
}

export function NotificationBell() {
  const { notifications, unread, bellOpen, setBellOpen, markNotificationsRead, clearNotifications } = useLive();
  const root = useRef<HTMLDivElement>(null);
  const unreadWhenOpened = useRef(0);

  const close = useCallback(() => setBellOpen(false), [setBellOpen]);

  /* what was unread stays highlighted while the panel is open; it is marked read on close */
  useEffect(() => {
    if (bellOpen) unreadWhenOpened.current = unread;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [bellOpen]);
  const wasOpen = useRef(false);
  useEffect(() => {
    if (wasOpen.current && !bellOpen && unread > 0) void markNotificationsRead();
    wasOpen.current = bellOpen;
  }, [bellOpen, unread, markNotificationsRead]);

  useEffect(() => {
    if (!bellOpen) return;
    const onDown = (e: MouseEvent) => {
      if (!root.current?.contains(e.target as Node)) close();
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') close();
    };
    document.addEventListener('mousedown', onDown);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('mousedown', onDown);
      document.removeEventListener('keydown', onKey);
    };
  }, [bellOpen, close]);

  return (
    <div className="bell" ref={root}>
      <IconButton
        icon="bell"
        label={unread ? `Notifications, ${unread} unread` : 'Notifications'}
        aria-haspopup="dialog"
        aria-expanded={bellOpen}
        onClick={() => setBellOpen(!bellOpen)}
      />
      {unread > 0 ? <Badge count={unread} /> : null}
      {bellOpen ? (
        <section className="bellpanel glass glass--solid glass--xl" role="dialog" aria-label="Notifications">
          <header className="bellpanel__head">
            <h2 className="bellpanel__title">Notifications</h2>
            {notifications.length ? (
              <div style={{ display: 'flex', gap: 4 }}>
                {unread > 0 ? (
                  <Button size="sm" variant="ghost" onClick={() => void markNotificationsRead()}>
                    Mark all read
                  </Button>
                ) : null}
                <Button size="sm" variant="ghost" onClick={() => void clearNotifications()}>
                  Clear
                </Button>
              </div>
            ) : null}
          </header>
          {notifications.length ? (
            <ul className="bellpanel__list">
              {notifications.map((n) => (
                <NotificationRow key={n.id} n={n} />
              ))}
            </ul>
          ) : (
            <Empty art="🔔" title="You're all caught up">
              Pair requests, waves and hearts show up here the moment they arrive.
            </Empty>
          )}
          <span className="sr-only" aria-live="polite">
            <Icon name="bell" /> {unread} unread
          </span>
        </section>
      ) : null}
    </div>
  );
}

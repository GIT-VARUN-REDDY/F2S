import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { DiscoverFilters, ProfileDTO, ReactionKind } from '@twyne/shared';
import { endpoints } from '../lib/api';
import { useMedia } from '../lib/media';
import { navigate } from '../lib/router';
import { useSeo } from '../lib/seo';
import { useLive } from '../state/live';
import { useToast } from '../state/toast';
import { Avatar, Badge, Button, Empty, IconButton, Menu, MenuItem, Modal, Spinner } from '../ui/kit';
import { Icon } from '../ui/icons';
import { CardDeck } from '../components/CardDeck';
import { activeCount, DEFAULT_FILTERS, FiltersPanel, isDefault, loadFilters, saveFilters } from '../components/FiltersPanel';
import { PairRequestDialog } from '../components/PairRequestDialog';
import { ReportDialog } from '../components/ReportDialog';
import { cx } from '../lib/format';

export default function Discover() {
  useSeo({ title: 'Find your pair', noindex: true });
  const toast = useToast();
  const { pair, incoming, outgoing, acceptRequest, cancelRequest } = useLive();
  const desktop = useMedia('(min-width: 981px)');

  const [filters, setFilters] = useState<DiscoverFilters>(loadFilters);
  const [applied, setApplied] = useState(filters);
  const [items, setItems] = useState<ProfileDTO[]>([]);
  const [index, setIndex] = useState(0);
  const [cursor, setCursor] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [loadingMore, setLoadingMore] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [locationMissing, setLocationMissing] = useState(false);
  const [daily, setDaily] = useState<ProfileDTO | null>(null);
  const [skipped, setSkipped] = useState<string[]>([]);
  const [filtersOpen, setFiltersOpen] = useState(false);
  const [requestFor, setRequestFor] = useState<ProfileDTO | null>(null);
  const [reportFor, setReportFor] = useState<ProfileDTO | null>(null);
  const [blockFor, setBlockFor] = useState<ProfileDTO | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const gen = useRef(0);

  /* debounce filter edits: sliders fire on every pixel */
  useEffect(() => {
    saveFilters(filters);
    const t = window.setTimeout(() => setApplied(filters), 350);
    return () => window.clearTimeout(t);
  }, [filters]);

  const fetchPage = useCallback(async (f: DiscoverFilters, after: string | null) => {
    return endpoints.discover({ ...f, cursor: after });
  }, []);

  const reload = useCallback(
    async (f: DiscoverFilters) => {
      const my = ++gen.current;
      setLoading(true);
      setError(null);
      try {
        const page = await fetchPage(f, null);
        if (my !== gen.current) return;
        setItems(page.items);
        setCursor(page.nextCursor);
        setLocationMissing(page.locationMissing);
        setIndex(0);
        setSkipped([]);
      } catch (err) {
        if (my === gen.current) setError((err as Error).message);
      } finally {
        if (my === gen.current) setLoading(false);
      }
    },
    [fetchPage],
  );

  useEffect(() => {
    void reload(applied);
  }, [applied, reload]);

  useEffect(() => {
    endpoints
      .daily()
      .then((r) => setDaily(r.profile))
      .catch(() => undefined);
  }, []);

  /* keep a few cards ahead of the reader */
  useEffect(() => {
    if (loading || loadingMore || !cursor || index < items.length - 3) return;
    const my = gen.current;
    setLoadingMore(true);
    fetchPage(applied, cursor)
      .then((page) => {
        if (my !== gen.current) return;
        setItems((cur) => {
          const seen = new Set(cur.map((p) => p.id));
          return [...cur, ...page.items.filter((p) => !seen.has(p.id))];
        });
        setCursor(page.nextCursor);
      })
      .catch(() => undefined)
      .finally(() => setLoadingMore(false));
  }, [index, items.length, cursor, loading, loadingMore, applied, fetchPage]);

  const count = items.length;
  const current: ProfileDTO | undefined = items[index];
  const patch = (id: string, change: Partial<ProfileDTO>) => setItems((l) => l.map((p) => (p.id === id ? { ...p, ...change } : p)));

  const relationOf = (p: ProfileDTO): ProfileDTO['relation'] =>
    incoming.some((r) => r.user.id === p.id) ? 'received' : outgoing.some((r) => r.user.id === p.id) ? 'sent' : p.relation;

  /* ---- actions ---- */
  const skip = () => {
    if (!current) return;
    void endpoints.swipe(current.id, 'skip').catch(() => undefined);
    setSkipped((s) => [...s, current.id]);
    setIndex((i) => Math.min(i + 1, count));
  };

  const previous = async () => {
    if (index <= 0) return;
    const prev = items[index - 1];
    if (prev && skipped.includes(prev.id)) {
      setBusy('undo');
      try {
        await endpoints.undoSkip();
        setSkipped((s) => s.filter((id) => id !== prev.id));
      } catch (err) {
        toast.error((err as Error).message);
        setBusy(null);
        return;
      }
      setBusy(null);
    }
    setIndex(index - 1);
  };
  const previousIsSkip = index > 0 && skipped.includes(items[index - 1]?.id ?? '');

  const react = async (kind: ReactionKind) => {
    if (!current || current.reaction === kind) return;
    setBusy(kind);
    try {
      await endpoints.swipe(current.id, kind);
      patch(current.id, { reaction: kind });
      toast.show(kind === 'heart' ? `You sent ${current.name} a heart.` : `You waved at ${current.name}.`);
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(null);
    }
  };

  const pairAction = async () => {
    if (!current) return;
    const relation = relationOf(current);
    try {
      if (relation === 'received') {
        const req = incoming.find((r) => r.user.id === current.id);
        if (!req) return;
        setBusy('pair');
        await acceptRequest(req.id);
        toast.show(`You and ${current.name} are paired!`, { tone: 'success', action: { label: 'Open Pair Space', onClick: () => navigate('/pair') } });
      } else if (relation === 'sent') {
        const req = outgoing.find((r) => r.user.id === current.id);
        if (!req) return;
        setBusy('pair');
        await cancelRequest(req.id);
        patch(current.id, { relation: 'none' });
        toast.show('Request cancelled.');
      } else {
        setRequestFor(current);
      }
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(null);
    }
  };

  const block = async () => {
    if (!blockFor) return;
    setBusy('block');
    try {
      await endpoints.block(blockFor.id);
      const gone = items.findIndex((p) => p.id === blockFor.id);
      setItems((l) => l.filter((p) => p.id !== blockFor.id));
      if (gone !== -1 && gone < index) setIndex((i) => i - 1);
      toast.show(`${blockFor.name} is blocked. You can unblock them in Settings.`);
      setBlockFor(null);
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(null);
    }
  };

  const showDaily = () => {
    if (!daily) return;
    setItems((l) => [daily, ...l.slice(index).filter((p) => p.id !== daily.id)]);
    setIndex(0);
    setSkipped([]);
  };

  const pairLabel = useMemo(() => {
    if (!current) return 'Pair';
    const r = relationOf(current);
    return r === 'received' ? 'Accept request' : r === 'sent' ? 'Cancel request' : 'Pair';
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [current, incoming, outgoing]);
  const pairDisabled = !current || (!!pair && relationOf(current) !== 'sent');

  const filtersNode = <FiltersPanel value={filters} onChange={setFilters} locationMissing={locationMissing} />;
  const filterCount = activeCount(filters);
  const atEnd = !loading && !error && count > 0 && index >= count && !cursor;
  const dailyHere = daily && current?.id !== daily.id;

  return (
    <div className="page container discover">
      <header className="page__head">
        <div>
          <h1 className="page__title">Find your pair</h1>
          <p className="page__lead">Scroll, swipe or use the arrow keys. Everyone here finished their profile.</p>
        </div>
        {!desktop ? (
          <Button icon="sliders" onClick={() => setFiltersOpen(true)}>
            Filters
            {filterCount ? <Badge count={filterCount} /> : null}
          </Button>
        ) : null}
      </header>

      {pair ? (
        <div className="notice glass glass--md" role="status">
          <Icon name="link" />
          <span className="grow">
            You are paired with <strong>{pair.partner.name}</strong>. You can keep browsing, but end your pair in Pair Space before sending new requests.
          </span>
          <Button size="sm" onClick={() => navigate('/pair')}>
            Open Pair Space
          </Button>
        </div>
      ) : null}

      <div className="discover__grid">
        {desktop ? (
          <aside className="discover__filters glass glass--lg" aria-label="Filters">
            <h2 className="discover__filters-title">
              Filters {filterCount ? <Badge count={filterCount} /> : null}
            </h2>
            {filtersNode}
          </aside>
        ) : null}

        <section className="discover__main" aria-label="Discover">
          {dailyHere && !loading ? (
            <button type="button" className="daily glass glass--md" onClick={showDaily}>
              <Avatar name={daily.name} photo={daily.photos[0]} size={44} online={daily.online} />
              <span className="daily__text">
                <strong>Daily Pick: {daily.name}</strong>
                <small>
                  {daily.compat}% match{daily.sharedInterests.length ? ` · ${daily.sharedInterests.length} shared interests` : ''}
                </small>
              </span>
              <span className="daily__go">
                <Icon name="sparkles" /> Meet
              </span>
            </button>
          ) : null}

          {loading ? (
            <div className="deck deck--loading" aria-busy="true">
              <div className="deck__stage">
                <div className="dcard skeleton" data-state="front" style={{ ['--o' as string]: 0 }} />
              </div>
              <Spinner label="Finding people" />
            </div>
          ) : error ? (
            <Empty
              art="📡"
              title="We couldn't load people"
              action={
                <Button variant="primary" onClick={() => void reload(applied)}>
                  Try again
                </Button>
              }
            >
              {error}
            </Empty>
          ) : count === 0 ? (
            <Empty
              art="🔭"
              title={isDefault(applied) ? "You're all caught up" : 'No one matches these filters'}
              action={
                isDefault(applied) ? (
                  <Button onClick={() => void reload(applied)} icon="refresh">
                    Check again
                  </Button>
                ) : (
                  <Button variant="primary" onClick={() => setFilters(DEFAULT_FILTERS)}>
                    Reset filters
                  </Button>
                )
              }
            >
              {isDefault(applied) ? 'New people join every day. Check back soon, or send a wave to someone you skipped.' : 'Try widening the age range or removing a filter.'}
            </Empty>
          ) : (
            <>
              <CardDeck
                items={items}
                index={Math.min(index, count)}
                onIndex={setIndex}
                renderMenu={(p) => (
                  <Menu
                    label={`More about ${p.name}`}
                    trigger={({ toggle, props }) => (
                      <button type="button" className="pcard__menu" aria-label={`More actions for ${p.name}`} onClick={toggle} {...props}>
                        <Icon name="more" />
                      </button>
                    )}
                  >
                    <MenuItem icon="flag" onClick={() => setReportFor(p)}>
                      Report
                    </MenuItem>
                    <MenuItem icon="ban" danger onClick={() => setBlockFor(p)}>
                      Block
                    </MenuItem>
                  </Menu>
                )}
              />

              {atEnd ? (
                <div className="deck__end glass glass--md">
                  <strong>You've seen everyone for now.</strong>
                  <span>Go back, loosen your filters, or check again later.</span>
                  <div style={{ display: 'flex', gap: 8, justifyContent: 'center' }}>
                    <Button onClick={() => void previous()} icon="undo" disabled={index <= 0}>
                      {previousIsSkip ? 'Undo skip' : 'Back'}
                    </Button>
                    <Button variant="primary" onClick={() => void reload(applied)} icon="refresh">
                      Check again
                    </Button>
                  </div>
                </div>
              ) : (
                <div className="actions" role="toolbar" aria-label="Actions for this person">
                  <IconButton icon="undo" tone="glass" round label={previousIsSkip ? 'Undo skip' : 'Previous person'} disabled={index <= 0 || busy === 'undo'} onClick={() => void previous()} />
                  <IconButton icon="x" tone="glass" round label="Skip" onClick={skip} disabled={!current} />
                  <IconButton icon="wave" tone="glass" round label="Wave" on={current?.reaction === 'wave'} onClick={() => void react('wave')} disabled={!current || busy === 'wave'} />
                  <IconButton icon="heart" tone="glass" round label="Send a heart" on={current?.reaction === 'heart'} className="actions__heart" onClick={() => void react('heart')} disabled={!current || busy === 'heart'} />
                  <Button
                    variant={current && relationOf(current) === 'sent' ? 'glass' : 'primary'}
                    size="lg"
                    icon={current && relationOf(current) === 'sent' ? 'x' : 'link'}
                    className={cx('actions__pair')}
                    loading={busy === 'pair'}
                    disabled={pairDisabled}
                    title={pair ? 'End your current pair to send new requests.' : undefined}
                    onClick={() => void pairAction()}
                  >
                    {pairLabel}
                  </Button>
                </div>
              )}
              {loadingMore ? <p className="deck__more">Loading more people…</p> : null}
            </>
          )}
        </section>
      </div>

      <Modal open={!desktop && filtersOpen} onClose={() => setFiltersOpen(false)} title="Filters" actions={<Button variant="primary" onClick={() => setFiltersOpen(false)}>Show people</Button>}>
        {filtersNode}
      </Modal>

      <PairRequestDialog profile={requestFor} onClose={() => setRequestFor(null)} onSent={(id) => patch(id, { relation: 'sent' })} />
      <ReportDialog
        open={!!reportFor}
        onClose={() => setReportFor(null)}
        userId={reportFor?.id ?? ''}
        name={reportFor?.name ?? ''}
      />
      <Modal
        open={!!blockFor}
        onClose={() => setBlockFor(null)}
        title={`Block ${blockFor?.name ?? ''}?`}
        description="They won't appear in Discover, and they won't be able to send you requests. You can unblock them in Settings."
        actions={
          <>
            <Button variant="ghost" onClick={() => setBlockFor(null)}>
              Cancel
            </Button>
            <Button variant="danger" loading={busy === 'block'} onClick={() => void block()}>
              Block
            </Button>
          </>
        }
      />
    </div>
  );
}

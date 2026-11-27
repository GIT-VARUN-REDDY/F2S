import { useEffect, useMemo, useState } from 'react';
import { ICEBREAKERS, REQUEST_NOTE_MAX, type ProfileDTO } from '@twyne/shared';
import { useLive } from '../state/live';
import { useToast } from '../state/toast';
import { navigate } from '../lib/router';
import { Avatar, Button, Chip, Field, Modal, Verified } from '../ui/kit';

interface Props {
  profile: ProfileDTO | null;
  onClose: () => void;
  /** Lets the caller update its own copy of the card (relation → "sent"). */
  onSent: (userId: string) => void;
}

/** A shuffled few, stable for the life of one dialog so the chips don't jump around while typing. */
const pick = () =>
  [...ICEBREAKERS]
    .map((t) => [Math.random(), t] as const)
    .sort((a, b) => a[0] - b[0])
    .slice(0, 5)
    .map(([, t]) => t);

export function PairRequestDialog({ profile, onClose, onSent }: Props) {
  const { sendRequest } = useLive();
  const toast = useToast();
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const suggestions = useMemo(pick, [profile?.id]);

  useEffect(() => setNote(''), [profile?.id]);

  const send = async () => {
    if (!profile) return;
    setBusy(true);
    try {
      const res = await sendRequest(profile.id, note.trim() || undefined);
      onSent(profile.id);
      onClose();
      if (res.paired) {
        toast.show(`You and ${profile.name} are paired!`, { tone: 'success', action: { label: 'Open Pair Space', onClick: () => navigate('/pair') } });
      } else {
        toast.success(`Request sent to ${profile.name}.`);
      }
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open={!!profile}
      onClose={onClose}
      title={profile ? `Pair with ${profile.name}?` : 'Pair request'}
      description="They get your request in their notifications. If they accept, your private Pair Space unlocks for both of you."
      actions={
        <>
          <Button variant="ghost" onClick={onClose}>
            Cancel
          </Button>
          <Button variant="primary" icon="link" loading={busy} onClick={send}>
            Send request
          </Button>
        </>
      }
    >
      {profile ? (
        <>
          <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
            <Avatar name={profile.name} photo={profile.photos[0]} size={52} online={profile.online} />
            <div>
              <strong>
                {profile.name}, {profile.age} {profile.verified ? <Verified /> : null}
              </strong>
              <div className="muted" style={{ fontSize: 'var(--fs-sm)' }}>
                {profile.compat}% match
                {profile.sharedInterests.length ? ` · ${profile.sharedInterests.length} shared` : ''}
              </div>
            </div>
          </div>
          <Field label="Add a note (optional)" htmlFor="pair-note" hint={`${note.length}/${REQUEST_NOTE_MAX}`}>
            <textarea id="pair-note" className="textarea" maxLength={REQUEST_NOTE_MAX} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Say hi, or pick an icebreaker below." />
          </Field>
          <div className="chip-row" role="group" aria-label="Icebreakers">
            {suggestions.map((s) => (
              <Chip key={s} onClick={() => setNote(s.slice(0, REQUEST_NOTE_MAX))} active={note === s}>
                {s}
              </Chip>
            ))}
          </div>
        </>
      ) : null}
    </Modal>
  );
}

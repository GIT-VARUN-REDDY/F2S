import { useEffect, useState } from 'react';
import { REPORT_REASONS, type ReportReason } from '@twyne/shared';
import { endpoints } from '../lib/api';
import { useToast } from '../state/toast';
import { Button, Field, Modal } from '../ui/kit';

interface Props {
  open: boolean;
  onClose: () => void;
  userId: string;
  name: string;
  /** Called after a successful report so the caller can hide the person if it wants to. */
  onReported?: () => void;
}

export function ReportDialog({ open, onClose, userId, name, onReported }: Props) {
  const toast = useToast();
  const [reason, setReason] = useState<ReportReason | null>(null);
  const [details, setDetails] = useState('');
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (open) {
      setReason(null);
      setDetails('');
    }
  }, [open]);

  const submit = async () => {
    if (!reason) return;
    setBusy(true);
    try {
      await endpoints.report(userId, reason, details.trim() || undefined);
      toast.success('Thanks. Our team will review your report.');
      onReported?.();
      onClose();
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      title={`Report ${name}`}
      description="Reports are private. The person is not told who reported them."
      actions={
        <>
          <Button variant="ghost" onClick={onClose}>
            Cancel
          </Button>
          <Button variant="danger" loading={busy} disabled={!reason} onClick={submit}>
            Send report
          </Button>
        </>
      }
    >
      <fieldset className="options">
        <legend className="sr-only">Reason</legend>
        {REPORT_REASONS.map((r) => (
          <label key={r.id} className="option">
            <input type="radio" name="report-reason" checked={reason === r.id} onChange={() => setReason(r.id)} />
            <span>{r.label}</span>
          </label>
        ))}
      </fieldset>
      <Field label="Anything else we should know? (optional)" htmlFor="report-details">
        <textarea id="report-details" className="textarea" maxLength={500} value={details} onChange={(e) => setDetails(e.target.value)} />
      </Field>
    </Modal>
  );
}

import { RevealImage } from '../ui/RevealImage';
import { useRef } from 'react';
import type { PhotoDTO, PhotoInput } from '@f2s/shared';
import { MAX_PHOTOS } from '@f2s/shared';
import { uploadImage } from '../lib/cloudinary';
import { uid } from '../lib/format';
import { useToast } from '../state/toast';
import { Icon } from '../ui/icons';

export interface PhotoItem {
  key: string;
  /** null while the upload is still running. */
  publicId: string | null;
  width: number;
  height: number;
  preview: string;
  progress: number;
  uploading: boolean;
}

export const photosFromDTO = (photos: PhotoDTO[]): PhotoItem[] =>
  photos.map((p) => ({ key: p.publicId, publicId: p.publicId, width: p.width, height: p.height, preview: p.url, progress: 1, uploading: false }));

export const photosToInput = (items: PhotoItem[]): PhotoInput[] =>
  items.filter((p): p is PhotoItem & { publicId: string } => !!p.publicId).map((p) => ({ publicId: p.publicId, width: p.width, height: p.height }));

interface Props {
  value: PhotoItem[];
  onChange: (next: PhotoItem[]) => void;
  max?: number;
  error?: string | null;
}

/**
 * Direct-to-Cloudinary uploads with per-photo progress. The component is controlled, but uploads finish
 * asynchronously, so updates go through `commit` (always applied to the latest list, never a stale one).
 */
export function PhotoUploader({ value, onChange, max = MAX_PHOTOS, error }: Props) {
  const toast = useToast();
  const input = useRef<HTMLInputElement>(null);
  const latest = useRef(value);
  latest.current = value;

  const commit = (fn: (list: PhotoItem[]) => PhotoItem[]) => {
    latest.current = fn(latest.current);
    onChange(latest.current);
  };

  const add = (files: FileList | null) => {
    if (!files) return;
    const room = max - latest.current.length;
    const picked = Array.from(files)
      .filter((f) => f.type.startsWith('image/') || /\.(heic|heif)$/i.test(f.name))
      .slice(0, Math.max(0, room));
    if (files.length > picked.length) toast.show(`You can add up to ${max} photos.`);
    for (const file of picked) {
      const key = uid();
      const preview = URL.createObjectURL(file);
      commit((l) => [...l, { key, publicId: null, width: 0, height: 0, preview, progress: 0, uploading: true }]);
      uploadImage('profile', file, (f) => commit((l) => l.map((p) => (p.key === key ? { ...p, progress: f } : p))))
        .then((r) => commit((l) => l.map((p) => (p.key === key ? { ...p, publicId: r.publicId, width: r.width, height: r.height, progress: 1, uploading: false } : p))))
        .catch((err: Error) => {
          commit((l) => l.filter((p) => p.key !== key));
          URL.revokeObjectURL(preview);
          toast.error(err.message);
        });
    }
    if (input.current) input.current.value = '';
  };

  const remove = (key: string) => {
    const item = latest.current.find((p) => p.key === key);
    if (item?.preview.startsWith('blob:')) URL.revokeObjectURL(item.preview);
    commit((l) => l.filter((p) => p.key !== key));
  };
  const makeMain = (key: string) =>
    commit((l) => {
      const item = l.find((p) => p.key === key);
      return item ? [item, ...l.filter((p) => p.key !== key)] : l;
    });

  return (
    <div>
      <ul className="photos" aria-label="Your photos">
        {value.map((p, i) => (
          <li className="photo" key={p.key}>
            <RevealImage src={p.preview} alt={`Photo ${i + 1}`} />
            {i === 0 ? <span className="photo__tag">Main</span> : null}
            {p.uploading ? (
              <span className="photo__progress" role="progressbar" aria-label="Uploading" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(p.progress * 100)}>
                <i style={{ width: `${Math.round(p.progress * 100)}%` }} />
              </span>
            ) : null}
            <button type="button" className="photo__remove" aria-label={`Remove photo ${i + 1}`} onClick={() => remove(p.key)}>
              <Icon name="x" />
            </button>
            {i > 0 && !p.uploading ? (
              <button type="button" className="photo__tag" style={{ top: 'auto', bottom: 8 }} onClick={() => makeMain(p.key)}>
                Make main
              </button>
            ) : null}
          </li>
        ))}
        {value.length < max ? (
          <li>
            <button type="button" className="photo photo--add" style={{ width: '100%' }} onClick={() => input.current?.click()}>
              <Icon name="plus" />
              Add photo
            </button>
          </li>
        ) : null}
      </ul>
      <input ref={input} type="file" accept="image/*,.heic,.heif" multiple hidden onChange={(e) => add(e.target.files)} />
      <p className={error ? 'field__error' : 'field__hint'} role={error ? 'alert' : undefined} style={{ marginTop: 10 }}>
        {error ?? `Add 1 to ${max} photos. The first one is your main photo. Clear, well-lit photos of you work best.`}
      </p>
    </div>
  );
}

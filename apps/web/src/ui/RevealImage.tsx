import type { ComponentPropsWithoutRef } from 'react';
import { cx } from '../lib/format';

type Props = ComponentPropsWithoutRef<'img'>;

/** Reveal decoded images, including cached images, without holding up the page. */
export function RevealImage({ className, src, srcSet, sizes, onLoad, ...props }: Props) {
  return (
    <img
      key={JSON.stringify([src, srcSet, sizes])}
      {...props}
      className={cx('img-fade', className)}
      src={src}
      srcSet={srcSet}
      sizes={sizes}
      ref={(image) => {
        if (image?.complete && image.naturalWidth > 0) image.classList.add('is-loaded');
      }}
      onLoad={(event) => {
        event.currentTarget.classList.add('is-loaded');
        onLoad?.(event);
      }}
    />
  );
}

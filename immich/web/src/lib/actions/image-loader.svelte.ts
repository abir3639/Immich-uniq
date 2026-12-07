import { cancelImageUrl } from '#lib/utils/sw-messaging.ts';

export function loadImage(src: string, onLoad: () => void, onError: () => void, onStart?: () => void) {
  let destroyed = false;

  const img = document.createElement('img');
  img.decoding = 'async';
  img.setAttribute('fetchpriority', 'low');

  const handleLoad = () => {
    if (destroyed) {
      return;
    }
    if (typeof img.decode === 'function') {
      void img
        .decode()
        .catch(() => undefined)
        .finally(() => {
          if (!destroyed) {
            onLoad();
          }
        });
      return;
    }
    onLoad();
  };
  const handleError = () => !destroyed && onError();

  img.addEventListener('load', handleLoad);
  img.addEventListener('error', handleError);

  onStart?.();
  img.src = src;

  return () => {
    destroyed = true;
    img.removeEventListener('load', handleLoad);
    img.removeEventListener('error', handleError);
    cancelImageUrl(src);
    img.remove();
  };
}

export type LoadImageFunction = typeof loadImage;

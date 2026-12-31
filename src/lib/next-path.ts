/** Opens the league or the venue, whichever this person has. */
export const START = '/start';

/** Where to go after signing in. Anything that could lead to another site becomes the usual first page. */
export function safeNext(path: string | null | undefined): string {
  if (!path?.startsWith('/')) return START;
  try {
    const url = new URL(path, 'http://app.invalid');
    if (url.origin !== 'http://app.invalid' || url.pathname.startsWith('//')) return START;
    return url.pathname + url.search;
  } catch {
    return START;
  }
}

/** The join code in a link from a QR code, or null for any other page. */
export const joinCodeIn = (path: string) => path.match(/^\/join\/([a-z0-9]+)$/i)?.[1] ?? null;
